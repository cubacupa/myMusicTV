import { Http, urlEncode } from '../common/Http';
import {
  asArray,
  asNum,
  asObject,
  asStr,
  decodeHtmlEntities,
  formatPlayCount,
  parseJson,
} from '../common/Json';
import {
  SonglistDetail,
  SonglistInfo,
  SonglistOrder,
  SonglistTag,
  SonglistTagGroup,
} from '../model/Catalog';
import { Quality, SourceID, Track } from '../model/Core';
import { buildNetEaseTrack, buildQqTrack } from './BoardCatalog';
import { isKugouVip, isKuwoTrial } from './PayFilter';
import { SearchCatalog } from './SearchCatalog';

const UA: string = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15';
const KG_UA: string =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 9_1 like Mac OS X) AppleWebKit/601.1.46 (KHTML, like Gecko) Version/9.0 Mobile/13B143 Safari/601.1';

/**
 * 歌单广场（对应原项目 source/catalog/SonglistCatalog.kt）。
 * 每个平台提供：排序项 orders、分类标签 fetchTags、推荐列表 fetchRecommended、详情 fetchDetail。
 */
export class SonglistService {
  source: SourceID = SourceID.KW;
  orders: SonglistOrder[] = [];

  async fetchTags(): Promise<SonglistTagGroup[]> {
    return [];
  }

  async fetchRecommended(order: SonglistOrder, tag: SonglistTag, page: number): Promise<SonglistInfo[]> {
    return [];
  }

  async fetchDetail(list: SonglistInfo): Promise<SonglistDetail> {
    return new SonglistDetail(list, []);
  }
}

function playCountOf(n: number): string {
  return n > 0 ? formatPlayCount(n) : '';
}

function updatedInfo(base: SonglistInfo, name: string, author: string, pic: string, count: number): SonglistInfo {
  const info = new SonglistInfo(base.id, base.source, name.length > 0 ? name : base.name);
  info.author = author.length > 0 ? author : base.author;
  info.picURL = pic.length > 0 ? pic : base.picURL;
  info.trackCount = count > 0 ? count : base.trackCount;
  info.playCount = base.playCount;
  return info;
}

function decodeText(s: string): string {
  return s.split('&nbsp;').join(' ').split('&amp;').join('&');
}

function kuwoFormats(formats: string): string[] {
  return formats.split('|');
}

// ── 酷我 ──────────────────────────────────────────────

class KuwoSonglist extends SonglistService {
  constructor() {
    super();
    this.source = SourceID.KW;
    this.orders = [new SonglistOrder('new', '最新'), new SonglistOrder('hot', '最热')];
  }

  async fetchRecommended(order: SonglistOrder, tag: SonglistTag, page: number): Promise<SonglistInfo[]> {
    const url = tag.id.length === 0
      ? `http://wapi.kuwo.cn/api/pc/classify/playlist/getRcmPlayList?loginUid=0&loginSid=0&appUid=76039576&pn=${page}&rn=36&order=${order.id}`
      : `http://wapi.kuwo.cn/api/pc/classify/playlist/getTagPlayList?loginUid=0&loginSid=0&appUid=76039576&pn=${page}&id=${tag.id}&rn=36`;
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': UA }));
      if (json === null || asNum(json['code'], 0) !== 200) {
        return [];
      }
      const data = asObject(json['data']);
      if (data === null) {
        return [];
      }
      const raw = asArray(data['data']);
      const out: SonglistInfo[] = [];
      for (const it of raw) {
        const info = buildKuwoInfo(asObject(it));
        if (info !== null) {
          out.push(info);
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  async fetchTags(): Promise<SonglistTagGroup[]> {
    const url = 'http://wapi.kuwo.cn/api/pc/classify/playlist/getTagList?cmd=rcm_keyword_playlist'
      + '&user=0&prod=kwplayer_pc_9.0.5.0&vipver=9.0.5.0&source=kwplayer_pc_9.0.5.0'
      + '&loginUid=0&loginSid=0&appUid=76039576';
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': UA }));
      if (json === null || asNum(json['code'], 0) !== 200) {
        return [];
      }
      const raw = asArray(json['data']);
      const groups: SonglistTagGroup[] = [];
      for (const t of raw) {
        const type = asObject(t);
        if (type === null) {
          continue;
        }
        const name = asStr(type['name']);
        if (name.length === 0) {
          continue;
        }
        const items = asArray(type['data']);
        const tags: SonglistTag[] = [];
        for (const item of items) {
          const obj = asObject(item);
          if (obj === null || asStr(obj['digest']) !== '10000') {
            continue;
          }
          const id = asStr(obj['id']);
          if (id.length > 0) {
            tags.push(new SonglistTag(id, asStr(obj['name'])));
          }
        }
        if (tags.length > 0) {
          groups.push(new SonglistTagGroup(name, tags));
        }
      }
      return groups;
    } catch (e) {
      return [];
    }
  }

  async fetchDetail(list: SonglistInfo): Promise<SonglistDetail> {
    const url = 'http://nplserver.kuwo.cn/pl.svc?op=getlistinfo'
      + `&pid=${list.id}&pn=0&rn=300&encode=utf8&keyset=pl2012&identity=kuwo&pcmp4=1&vipver=MUSIC_9.0.5.0_W1&newver=1`;
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': UA }));
      if (json === null || asStr(json['result']) !== 'ok') {
        return new SonglistDetail(list, []);
      }
      const ml = asArray(json['musiclist']);
      const raw: Track[] = [];
      for (const it of ml) {
        const t = buildKuwoSonglistTrack(asObject(it));
        if (t !== null) {
          raw.push(t);
        }
      }
      const tracks = await SearchCatalog.fillKuwoCovers(raw);
      const info = updatedInfo(list,
        asStr(json['title']),
        asStr(json['uname']),
        asStr(json['pic']),
        asNum(json['total'], 0) > 0 ? asNum(json['total'], 0) : tracks.length);
      return new SonglistDetail(info, tracks);
    } catch (e) {
      return new SonglistDetail(list, []);
    }
  }
}

function buildKuwoInfo(d: Record<string, Object> | null): SonglistInfo | null {
  if (d === null) {
    return null;
  }
  const id = asStr(d['id']);
  if (id.length === 0) {
    return null;
  }
  const info = new SonglistInfo(id, SourceID.KW, decodeHtmlEntities(asStr(d['name'], '未知歌单')));
  info.author = decodeHtmlEntities(asStr(d['uname']));
  const pic = asStr(d['img']);
  info.picURL = pic.length > 0 ? pic : null;
  const total = asNum(d['total'], 0);
  info.trackCount = total > 0 ? total : null;
  info.playCount = playCountOf(asNum(d['listencnt'], 0));
  return info;
}

function buildKuwoSonglistTrack(d: Record<string, Object> | null): Track | null {
  if (d === null || isKuwoTrial(d)) {
    return null;
  }
  const id = asStr(d['id']);
  if (id.length === 0) {
    return null;
  }
  const codes = kuwoFormats(asStr(d['formats']));
  const qualities: Quality[] = [];
  if (codes.includes('MP3128')) {
    qualities.push(Quality.K128);
  }
  if (codes.includes('MP3H')) {
    qualities.push(Quality.K320);
  }
  if (codes.includes('ALFLAC')) {
    qualities.push(Quality.FLAC);
  }
  if (codes.includes('HIRFLAC') || codes.includes('AC4256')) {
    qualities.push(Quality.FLAC24);
  }
  if (qualities.length === 0) {
    qualities.push(Quality.K128);
    qualities.push(Quality.K320);
  }
  const t = new Track(
    Track.makeID(SourceID.KW, id),
    decodeText(asStr(d['name'], '未知')),
    decodeText(asStr(d['artist'])),
    SourceID.KW,
    id,
  );
  if (t.singer.length === 0) {
    t.singer = '未知歌手';
  }
  const album = decodeText(asStr(d['album']));
  t.albumName = album.length > 0 ? album : null;
  const albumId = asStr(d['albumid']);
  t.albumId = albumId.length > 0 ? albumId : null;
  const durStr = asStr(d['song_duration']).length > 0 ? asStr(d['song_duration']) : asStr(d['duration']);
  const dur = Number(durStr);
  t.duration = Number.isNaN(dur) || dur <= 0 ? null : Math.floor(dur);
  t.qualities = qualities;
  if (asStr(d['MVFLAG']) === '1') {
    t.extras['mvId'] = id;
  }
  return t;
}

// ── 网易云 ────────────────────────────────────────────

class NetEaseSonglist extends SonglistService {
  constructor() {
    super();
    this.source = SourceID.WY;
    this.orders = [new SonglistOrder('hot', '最热')];
  }

  async fetchRecommended(order: SonglistOrder, tag: SonglistTag, page: number): Promise<SonglistInfo[]> {
    const limit = 36;
    const offset = (page - 1) * limit;
    const catName = tag.id.length === 0 ? '全部' : tag.name;
    const url = `https://music.163.com/api/playlist/list?cat=${urlEncode(catName)}`
      + `&order=${order.id}&limit=${limit}&offset=${offset}`;
    try {
      const json = parseJson(await Http.getText(url, refererHeaders()));
      if (json === null) {
        return [];
      }
      const arr = asArray(json['playlists']);
      const out: SonglistInfo[] = [];
      for (const it of arr) {
        const info = buildNetEaseInfo(asObject(it));
        if (info !== null) {
          out.push(info);
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  async fetchTags(): Promise<SonglistTagGroup[]> {
    return staticNetEaseTags();
  }

  async fetchDetail(list: SonglistInfo): Promise<SonglistDetail> {
    const v6 = await this.fetchDetailV6(list);
    if (v6 !== null) {
      return v6;
    }
    try {
      const json = parseJson(await Http.getText(`https://music.163.com/api/playlist/detail?id=${list.id}`,
        refererHeaders()));
      if (json === null) {
        return new SonglistDetail(list, []);
      }
      const result = asObject(json['result']);
      if (result === null) {
        return new SonglistDetail(list, []);
      }
      const arr = asArray(result['tracks']);
      const tracks: Track[] = [];
      for (const it of arr) {
        const t = buildNetEaseTrack(asObject(it));
        if (t !== null) {
          tracks.push(t);
        }
      }
      const creator = asObject(result['creator']);
      const info = updatedInfo(list, asStr(result['name']),
        creator !== null ? asStr(creator['nickname']) : '',
        asStr(result['coverImgUrl']),
        asNum(result['trackCount'], 0) > 0 ? asNum(result['trackCount'], 0) : tracks.length);
      return new SonglistDetail(info, tracks);
    } catch (e) {
      return new SonglistDetail(list, []);
    }
  }

  private async fetchDetailV6(list: SonglistInfo): Promise<SonglistDetail | null> {
    try {
      const json = parseJson(await Http.postForm('https://music.163.com/api/v6/playlist/detail',
        `id=${list.id}&n=100000&s=8`, refererHeaders()));
      if (json === null) {
        return null;
      }
      const pl = asObject(json['playlist']);
      if (pl === null) {
        return null;
      }
      const idArr = asArray(pl['trackIds']);
      const ids: string[] = [];
      for (const it of idArr) {
        const obj = asObject(it);
        if (obj === null) {
          continue;
        }
        const id = asStr(obj['id']);
        if (id.length > 0) {
          ids.push(id);
        }
      }
      if (ids.length === 0) {
        return null;
      }
      const tracks = await fetchNetEaseByIds(ids);
      if (tracks.length === 0) {
        return null;
      }
      const creator = asObject(pl['creator']);
      const info = updatedInfo(list, asStr(pl['name']),
        creator !== null ? asStr(creator['nickname']) : '',
        asStr(pl['coverImgUrl']),
        tracks.length);
      return new SonglistDetail(info, tracks);
    } catch (e) {
      return null;
    }
  }
}

function refererHeaders(): Record<string, string> {
  return { 'Referer': 'https://music.163.com/', 'User-Agent': UA };
}

async function fetchNetEaseByIds(ids: string[]): Promise<Track[]> {
  const byId: Map<string, Track> = new Map<string, Track>();
  for (let i = 0; i < ids.length; i += 100) {
    const chunk = ids.slice(i, i + 100);
    const idsParam = urlEncode(`[${chunk.join(',')}]`);
    try {
      const json = parseJson(await Http.getText(`https://music.163.com/api/song/detail/?ids=${idsParam}`,
        refererHeaders()));
      if (json === null) {
        continue;
      }
      const arr = asArray(json['songs']);
      for (const it of arr) {
        const t = buildNetEaseTrack(asObject(it));
        if (t !== null) {
          byId.set(t.songmid, t);
        }
      }
    } catch (e) {
      // 单批失败继续下一批
    }
  }
  const out: Track[] = [];
  for (const id of ids) {
    const t = byId.get(id);
    if (t !== undefined) {
      out.push(t);
    }
  }
  return out;
}

function buildNetEaseInfo(d: Record<string, Object> | null): SonglistInfo | null {
  if (d === null) {
    return null;
  }
  const id = asStr(d['id']);
  if (id.length === 0) {
    return null;
  }
  const creator = asObject(d['creator']);
  const info = new SonglistInfo(id, SourceID.WY, decodeHtmlEntities(asStr(d['name'], '未知歌单')));
  info.author = decodeHtmlEntities(creator !== null ? asStr(creator['nickname']) : '');
  const pic = asStr(d['coverImgUrl']);
  info.picURL = pic.length > 0 ? pic : null;
  const count = asNum(d['trackCount'], 0);
  info.trackCount = count > 0 ? count : null;
  info.playCount = playCountOf(asNum(d['playCount'], 0));
  return info;
}

function staticNetEaseTags(): SonglistTagGroup[] {
  return [
    tagGroup('语种', ['华语', '欧美', '日语', '韩语', '粤语', '小语种']),
    tagGroup('风格', ['流行', '摇滚', '民谣', '电子', '舞曲', '说唱', '轻音乐', '爵士', '乡村', 'R&B/Soul',
      '古典', '民族', '英伦', '金属', '朋克', '蓝调', '雷鬼', '世界音乐', '拉丁', '另类/独立', 'New Age',
      '古风', '后摇', 'Bossa Nova']),
    tagGroup('场景', ['清晨', '夜晚', '学习', '工作', '午休', '下午茶', '地铁', '驾车', '运动', '旅行',
      '散步', '酒吧']),
    tagGroup('情感', ['怀旧', '清新', '浪漫', '性感', '伤感', '治愈', '放松', '孤独', '感动', '兴奋',
      '快乐', '安静', '思念']),
    tagGroup('主题', ['影视原声', 'ACG', '儿童', '校园', '游戏', '70后', '80后', '90后', '网络歌曲',
      'KTV', '经典', '翻唱', '吉他', '钢琴', '器乐', '榜单', '00后']),
  ];
}

function tagGroup(name: string, names: string[]): SonglistTagGroup {
  const tags: SonglistTag[] = names.map((n: string): SonglistTag => new SonglistTag(n, n));
  return new SonglistTagGroup(name, tags);
}

// ── QQ 音乐 ───────────────────────────────────────────

class QQSonglist extends SonglistService {
  constructor() {
    super();
    this.source = SourceID.TX;
    this.orders = [new SonglistOrder('5', '最热'), new SonglistOrder('2', '最新')];
  }

  async fetchRecommended(order: SonglistOrder, tag: SonglistTag, page: number): Promise<SonglistInfo[]> {
    const size = 36;
    const comm: Record<string, Object> = { 'cv': 1602, 'ct': 20 };
    const inner: Record<string, Object> = {};
    if (tag.id.length === 0) {
      const param: Record<string, Object> = {
        'id': 10000000,
        'sin': size * (page - 1),
        'size': size,
        'order': asNum(order.id, 5),
        'cur_page': page,
      };
      const playlist: Record<string, Object> = {
        'method': 'get_playlist_by_tag',
        'param': param,
        'module': 'playlist.PlayListPlazaServer',
      };
      inner['comm'] = comm;
      inner['playlist'] = playlist;
    } else {
      const cid = asNum(tag.id, 0);
      const param: Record<string, Object> = {
        'titleid': cid,
        'caller': '0',
        'category_id': cid,
        'size': size,
        'page': page - 1,
        'use_page': 1,
      };
      const playlist: Record<string, Object> = {
        'method': 'get_category_content',
        'param': param,
        'module': 'playlist.PlayListCategoryServer',
      };
      inner['comm'] = comm;
      inner['playlist'] = playlist;
    }
    const url = 'https://u.y.qq.com/cgi-bin/musicu.fcg?format=json&inCharset=utf-8&outCharset=utf-8'
      + `&notice=0&platform=wk_v15.json&needNewCode=0&data=${urlEncode(JSON.stringify(inner))}`;
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': UA }));
      if (json === null) {
        return [];
      }
      const plBlock = asObject(json['playlist']);
      if (plBlock === null) {
        return [];
      }
      const pdata = asObject(plBlock['data']);
      if (pdata === null) {
        return [];
      }
      const out: SonglistInfo[] = [];
      if (tag.id.length === 0) {
        const arr = asArray(pdata['v_playlist']);
        for (const it of arr) {
          const info = buildQqInfo(asObject(it));
          if (info !== null) {
            out.push(info);
          }
        }
      } else {
        const content = asObject(pdata['content']);
        if (content === null) {
          return [];
        }
        const items = asArray(content['v_item']);
        for (const it of items) {
          const obj = asObject(it);
          if (obj === null) {
            continue;
          }
          const info = buildQqInfo(asObject(obj['basic']));
          if (info !== null) {
            out.push(info);
          }
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  async fetchTags(): Promise<SonglistTagGroup[]> {
    const url = 'https://u.y.qq.com/cgi-bin/musicu.fcg?loginUin=0&hostUin=0&format=json&inCharset=utf-8'
      + '&outCharset=utf-8&notice=0&platform=wk_v15.json&needNewCode=0'
      + '&data=%7B%22tags%22%3A%7B%22method%22%3A%22get_all_categories%22%2C%22param%22%3A%7B%22qq%22%3A%22%22%7D%2C%22module%22%3A%22playlist.PlaylistAllCategoriesServer%22%7D%7D';
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': UA }));
      if (json === null) {
        return [];
      }
      const tagsBlock = asObject(json['tags']);
      if (tagsBlock === null) {
        return [];
      }
      const data = asObject(tagsBlock['data']);
      if (data === null) {
        return [];
      }
      const groups = asArray(data['v_group']);
      const out: SonglistTagGroup[] = [];
      for (const g of groups) {
        const obj = asObject(g);
        if (obj === null) {
          continue;
        }
        const name = asStr(obj['group_name']);
        if (name.length === 0) {
          continue;
        }
        const items = asArray(obj['v_item']);
        const tags: SonglistTag[] = [];
        for (const item of items) {
          const o = asObject(item);
          if (o === null) {
            continue;
          }
          const id = asStr(o['id']);
          if (id.length > 0) {
            tags.push(new SonglistTag(id, asStr(o['name'])));
          }
        }
        if (tags.length > 0) {
          out.push(new SonglistTagGroup(name, tags));
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  async fetchDetail(list: SonglistInfo): Promise<SonglistDetail> {
    const url = 'https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&json=1&utf8=1'
      + `&onlysong=0&new_format=1&disstid=${list.id}&format=json&inCharset=utf8&outCharset=utf-8`
      + '&notice=0&platform=yqq.json&needNewCode=0';
    const headers: Record<string, string> = {
      'Origin': 'https://y.qq.com',
      'Referer': `https://y.qq.com/n/yqq/playsquare/${list.id}.html`,
      'User-Agent': UA,
    };
    try {
      const json = parseJson(await Http.getText(url, headers));
      if (json === null) {
        return new SonglistDetail(list, []);
      }
      const cdArr = asArray(json['cdlist']);
      if (cdArr.length === 0) {
        return new SonglistDetail(list, []);
      }
      const cd = asObject(cdArr[0]);
      if (cd === null) {
        return new SonglistDetail(list, []);
      }
      const songs = asArray(cd['songlist']);
      const tracks: Track[] = [];
      for (const it of songs) {
        const t = buildQqTrack(asObject(it));
        if (t !== null) {
          tracks.push(t);
        }
      }
      const info = updatedInfo(list, asStr(cd['dissname']), asStr(cd['nickname']),
        asStr(cd['logo']), tracks.length);
      return new SonglistDetail(info, tracks);
    } catch (e) {
      return new SonglistDetail(list, []);
    }
  }
}

function buildQqInfo(d: Record<string, Object> | null): SonglistInfo | null {
  if (d === null) {
    return null;
  }
  const id = asStr(d['tid']);
  if (id.length === 0) {
    return null;
  }
  let creator = asObject(d['creator_info']);
  if (creator === null) {
    creator = asObject(d['creator']);
  }
  const cover = asObject(d['cover']);
  let pic = asStr(d['cover_url_medium']);
  if (pic.length === 0) {
    pic = asStr(d['cover_url_big']);
  }
  if (pic.length === 0 && cover !== null) {
    pic = asStr(cover['medium_url']);
  }
  if (pic.length === 0 && cover !== null) {
    pic = asStr(cover['default_url']);
  }
  const info = new SonglistInfo(id, SourceID.TX, decodeHtmlEntities(asStr(d['title'], '未知歌单')));
  info.author = decodeHtmlEntities(creator !== null ? asStr(creator['nick']) : '');
  info.picURL = pic.length > 0 ? pic : null;
  const songIds = asArray(d['song_ids']);
  info.trackCount = songIds.length > 0 ? songIds.length : null;
  let plays = asNum(d['access_num'], 0);
  if (plays <= 0) {
    plays = asNum(d['play_cnt'], 0);
  }
  info.playCount = playCountOf(plays);
  return info;
}

// ── 酷狗 ──────────────────────────────────────────────

class KugouSonglist extends SonglistService {
  constructor() {
    super();
    this.source = SourceID.KG;
    this.orders = [
      new SonglistOrder('5', '推荐'), new SonglistOrder('6', '最热'), new SonglistOrder('7', '最新'),
      new SonglistOrder('3', '热藏'), new SonglistOrder('8', '飙升'),
    ];
  }

  async fetchRecommended(order: SonglistOrder, tag: SonglistTag, page: number): Promise<SonglistInfo[]> {
    const url = `http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_ajax=1&cdn=cdn`
      + `&t=${order.id}&c=${tag.id}&p=${page}`;
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': KG_UA }));
      if (json === null) {
        return [];
      }
      const arr = asArray(json['special_db']);
      const out: SonglistInfo[] = [];
      for (const it of arr) {
        const d = asObject(it);
        if (d === null) {
          continue;
        }
        const id = asStr(d['specialid']);
        if (id.length === 0) {
          continue;
        }
        const info = new SonglistInfo(id, SourceID.KG,
          decodeHtmlEntities(asStr(d['specialname'], '未知歌单')));
        info.author = decodeHtmlEntities(asStr(d['nickname']));
        let img = asStr(d['img']);
        if (img.length === 0) {
          img = asStr(d['imgurl']);
        }
        info.picURL = img.length > 0 ? img.split('{size}').join('240') : null;
        const count = asNum(d['songcount'], 0);
        info.trackCount = count > 0 ? count : null;
        const playsText = asStr(d['total_play_count']);
        info.playCount = playsText.length > 0 ? playsText : playCountOf(asNum(d['play_count'], 0));
        out.push(info);
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  async fetchTags(): Promise<SonglistTagGroup[]> {
    const url = 'http://www2.kugou.kugou.com/yueku/v9/special/getSpecial?is_smarty=1&';
    try {
      const json = parseJson(await Http.getText(url, { 'User-Agent': KG_UA }));
      if (json === null || asNum(json['status'], 0) !== 1) {
        return [];
      }
      const data = asObject(json['data']);
      if (data === null) {
        return [];
      }
      const tagids = asObject(data['tagids']);
      if (tagids === null) {
        return [];
      }
      const out: SonglistTagGroup[] = [];
      for (const name of Object.keys(tagids)) {
        const group = asObject(tagids[name]);
        if (group === null) {
          continue;
        }
        const items = asArray(group['data']);
        const tags: SonglistTag[] = [];
        for (const item of items) {
          const o = asObject(item);
          if (o === null) {
            continue;
          }
          const id = asStr(o['id']);
          if (id.length > 0) {
            tags.push(new SonglistTag(id, asStr(o['name'])));
          }
        }
        if (tags.length > 0) {
          out.push(new SonglistTagGroup(name, tags));
        }
      }
      return out;
    } catch (e) {
      return [];
    }
  }

  async fetchDetail(list: SonglistInfo): Promise<SonglistDetail> {
    const htmlUrl = `http://www2.kugou.kugou.com/yueku/v9/special/single/${list.id}-5-9999.html`;
    try {
      const html = await Http.getText(htmlUrl, { 'User-Agent': KG_UA });
      const hashes = extractHashes(html);
      if (hashes.length === 0) {
        return new SonglistDetail(list, []);
      }
      const tracks = await resolveHashes(hashes);
      return new SonglistDetail(updatedInfo(list, '', '', '', tracks.length), tracks);
    } catch (e) {
      return new SonglistDetail(list, []);
    }
  }
}

function extractHashes(html: string): string[] {
  const marker = 'global.data = ';
  const start = html.indexOf(marker);
  if (start < 0) {
    return [];
  }
  const after = html.substring(start + marker.length);
  const end = after.indexOf('];');
  if (end < 0) {
    return [];
  }
  const arrLiteral = after.substring(0, end + 1);
  try {
    const arr = asArray(JSON.parse(arrLiteral) as Object);
    const out: string[] = [];
    for (const it of arr) {
      const obj = asObject(it);
      if (obj === null) {
        continue;
      }
      const hash = asStr(obj['hash']);
      if (hash.length > 0) {
        out.push(hash.toUpperCase());
      }
    }
    return out;
  } catch (e) {
    return [];
  }
}

async function resolveHashes(hashes: string[]): Promise<Track[]> {
  const out: Track[] = [];
  for (let i = 0; i < hashes.length; i += 100) {
    const chunk = hashes.slice(i, i + 100);
    const part = await resolveChunk(chunk);
    for (const t of part) {
      out.push(t);
    }
  }
  return out;
}

async function resolveChunk(hashes: string[]): Promise<Track[]> {
  if (hashes.length === 0) {
    return [];
  }
  const data: Object[] = [];
  for (const h of hashes) {
    const item: Record<string, Object> = { 'hash': h };
    data.push(item);
  }
  const body: Record<string, Object> = {
    'area_code': '1',
    'show_privilege': 1,
    'show_album_info': '1',
    'is_publish': '',
    'appid': 1005,
    'clientver': 11451,
    'mid': '1',
    'dfid': '-',
    'clienttime': 1586163263991,
    'key': 'OIlwieks28dk2k092lksi2UIkp',
    'fields': 'album_info,author_name,audio_info,ori_audio_name,base,songname',
    'data': data,
  };
  const headers: Record<string, string> = {
    'KG-THash': '13a3164',
    'KG-RC': '1',
    'KG-Fake': '0',
    'KG-RF': '00869891',
    'User-Agent': 'Android712-AndroidPhone-11451-376-0-FeeCacheUpdate-wifi',
    'x-router': 'kmr.service.kugou.com',
  };
  try {
    const json = parseJson(await Http.postJson('http://gateway.kugou.com/v2/album_audio/audio',
      JSON.stringify(body), headers));
    if (json === null) {
      return [];
    }
    const outer = asArray(json['data']);
    const out: Track[] = [];
    for (const row of outer) {
      let d: Record<string, Object> | null = null;
      if (row instanceof Array) {
        const arr = row as Object[];
        if (arr.length > 0) {
          d = asObject(arr[0]);
        }
      } else {
        d = asObject(row);
      }
      const t = buildKgSonglistTrack(d);
      if (t !== null) {
        out.push(t);
      }
    }
    return out;
  } catch (e) {
    return [];
  }
}

function buildKgSonglistTrack(d: Record<string, Object> | null): Track | null {
  if (d === null) {
    return null;
  }
  const audio = asObject(d['audio_info']);
  if (audio === null || isKugouVip(audio)) {
    return null;
  }
  const hash = asStr(audio['hash']);
  if (hash.length === 0) {
    return null;
  }
  let audioId = asStr(audio['audio_id']);
  if (audioId.length === 0) {
    audioId = hash;
  }
  const albumInfo = asObject(d['album_info']);
  const albumId = albumInfo !== null ? asStr(albumInfo['album_id']) : '';
  const durMs = asNum(audio['timelength'], 0);
  const qualities: Quality[] = [];
  if (asNum(audio['filesize'], 0) !== 0) {
    qualities.push(Quality.K128);
  }
  if (asNum(audio['filesize_320'], 0) !== 0) {
    qualities.push(Quality.K320);
  }
  if (asNum(audio['filesize_flac'], 0) !== 0) {
    qualities.push(Quality.FLAC);
  }
  if (asNum(audio['filesize_high'], 0) !== 0) {
    qualities.push(Quality.FLAC24);
  }
  if (qualities.length === 0) {
    qualities.push(Quality.K128);
  }
  let name = asStr(d['songname']);
  if (name.length === 0) {
    name = asStr(d['ori_audio_name'], '未知');
  }
  const t = new Track(Track.makeID(SourceID.KG, audioId), decodeText(name),
    decodeText(asStr(d['author_name'])), SourceID.KG, audioId);
  if (t.singer.length === 0) {
    t.singer = '未知歌手';
  }
  if (albumInfo !== null) {
    const albumName = decodeText(asStr(albumInfo['album_name']));
    t.albumName = albumName.length > 0 ? albumName : null;
  }
  t.albumId = albumId.length > 0 ? albumId : null;
  t.duration = durMs > 0 ? Math.floor(durMs / 1000) : null;
  let pic = '';
  if (albumInfo !== null) {
    pic = asStr(albumInfo['sizable_cover']).split('{size}').join('240');
  }
  t.picURL = pic.length > 0 ? pic : null;
  t.qualities = qualities;
  t.extras['hash'] = hash;
  if (albumId.length > 0) {
    t.extras['albumId'] = albumId;
  }
  let mv = asStr(audio['mvhash']);
  if (mv.length === 0) {
    mv = asStr(audio['mv_hash']);
  }
  if (mv.length > 0) {
    t.extras['mvId'] = mv;
  }
  return t;
}

export class Songlists {
  private static services: SonglistService[] = [
    new KuwoSonglist(), new NetEaseSonglist(), new KugouSonglist(), new QQSonglist(),
  ];

  static serviceFor(source: SourceID): SonglistService | null {
    for (const svc of Songlists.services) {
      if (svc.source === source) {
        return svc;
      }
    }
    return null;
  }
}
