import { Http } from '../common/Http';
import { asArray, asNum, asObject, asStr, parseJson } from '../common/Json';
import { BoardInfo } from '../model/Catalog';
import { Quality, SourceID, Track } from '../model/Core';
import { SearchCatalog } from './SearchCatalog';
import { isKugouVip, isKuwoTrial, isNetEaseVip, isQqVip } from './PayFilter';

/**
 * 各平台排行榜（对应原项目 source/catalog/BoardCatalog.kt）。
 * 榜单主体写死在 list 里，进页面时再调 fetchBoards 补封面；
 * fetchTracks 拉某个榜单的歌曲。
 */
export class BoardService {
  source: SourceID = SourceID.KW;
  list: BoardInfo[] = [];

  async fetchBoards(): Promise<BoardInfo[]> {
    return this.list;
  }

  async fetchTracks(bangid: string, page: number): Promise<Track[]> {
    return [];
  }
}

function decodeKuwo(s: string): string {
  return s.split('&nbsp;').join(' ').split('&amp;').join('&');
}

function kuwoFormats(formats: string): Quality[] {
  const codes = formats.split('|');
  const qs: Quality[] = [];
  if (codes.includes('MP3128')) {
    qs.push(Quality.K128);
  }
  if (codes.includes('MP3H')) {
    qs.push(Quality.K320);
  }
  if (codes.includes('ALFLAC') || codes.includes('HIRFLAC')) {
    qs.push(Quality.FLAC);
  }
  if (codes.includes('AC4256') || codes.includes('DDJOC768')) {
    qs.push(Quality.FLAC24);
  }
  if (qs.length === 0) {
    qs.push(Quality.K128);
    qs.push(Quality.K320);
  }
  return qs;
}

function buildKuwoTrack(d: Record<string, Object> | null): Track | null {
  if (d === null || isKuwoTrial(d)) {
    return null;
  }
  const id = asStr(d['id']);
  if (id.length === 0) {
    return null;
  }
  // 酷我榜单里 duration 是「上榜时长(天)」，song_duration 才是歌曲秒数
  const durStr = asStr(d['song_duration']).length > 0 ? asStr(d['song_duration']) : asStr(d['duration']);
  const dur = Number(durStr);
  const t = new Track(
    Track.makeID(SourceID.KW, id),
    decodeKuwo(asStr(d['name'], '未知')),
    decodeKuwo(asStr(d['artist'])),
    SourceID.KW,
    id,
  );
  if (t.singer.length === 0) {
    t.singer = '未知歌手';
  }
  const album = decodeKuwo(asStr(d['album']));
  t.albumName = album.length > 0 ? album : null;
  const albumId = asStr(d['albumid']);
  t.albumId = albumId.length > 0 ? albumId : null;
  t.duration = Number.isNaN(dur) || dur <= 0 ? null : Math.floor(dur);
  t.qualities = kuwoFormats(asStr(d['formats']));
  if (asStr(d['MVFLAG']) === '1') {
    t.extras['mvId'] = id;
  }
  return t;
}

class KuwoBoard extends BoardService {
  constructor() {
    super();
    this.source = SourceID.KW;
    this.list = [
      new BoardInfo('kw__93', SourceID.KW, '93', '飙升榜'),
      new BoardInfo('kw__16', SourceID.KW, '16', '热歌榜'),
      new BoardInfo('kw__17', SourceID.KW, '17', '新歌榜'),
      new BoardInfo('kw__158', SourceID.KW, '158', '抖音热歌榜'),
      new BoardInfo('kw__187', SourceID.KW, '187', '流行趋势榜'),
      new BoardInfo('kw__104', SourceID.KW, '104', '华语榜'),
      new BoardInfo('kw__182', SourceID.KW, '182', '粤语榜'),
      new BoardInfo('kw__22', SourceID.KW, '22', '欧美榜'),
      new BoardInfo('kw__184', SourceID.KW, '184', '韩语榜'),
      new BoardInfo('kw__183', SourceID.KW, '183', '日语榜'),
      new BoardInfo('kw__26', SourceID.KW, '26', '经典怀旧榜'),
      new BoardInfo('kw__278', SourceID.KW, '278', '古风音乐榜'),
      new BoardInfo('kw__242', SourceID.KW, '242', '电音榜'),
      new BoardInfo('kw__186', SourceID.KW, '186', 'ACG神曲榜'),
      new BoardInfo('kw__284', SourceID.KW, '284', '热评榜'),
      new BoardInfo('kw__64', SourceID.KW, '64', '影视金曲榜'),
      new BoardInfo('kw__12', SourceID.KW, '12', 'Billboard榜'),
    ];
  }

  async fetchBoards(): Promise<BoardInfo[]> {
    const url = 'http://qukudata.kuwo.cn/q.k?op=query&cont=tree&node=2&pn=0&rn=200&fmt=json&level=2';
    try {
      const json = parseJson(await Http.getText(url));
      if (json === null) {
        return this.list;
      }
      const children = asArray(json['child']);
      const picMap: Map<string, string> = new Map<string, string>();
      for (const c of children) {
        const obj = asObject(c);
        if (obj === null) {
          continue;
        }
        const bangid = asStr(obj['sourceid']);
        const pic = asStr(obj['pic']);
        if (bangid.length > 0 && pic.length > 0) {
          picMap.set(bangid, pic);
        }
      }
      return this.list.map((b: BoardInfo): BoardInfo => {
        const pic = picMap.get(b.bangid);
        if (pic !== undefined) {
          b.picURL = pic;
        }
        return b;
      });
    } catch (e) {
      return this.list;
    }
  }

  async fetchTracks(bangid: string, page: number): Promise<Track[]> {
    const pn = Math.max(0, page - 1);
    const url = `http://kbangserver.kuwo.cn/ksong.s?from=pc&fmt=json&pn=${pn}&rn=100`
      + `&type=bang&data=content&id=${bangid}&show_copyright_off=0&pcmp4=1&isbang=1`;
    try {
      const json = parseJson(await Http.getText(url));
      if (json === null) {
        return [];
      }
      const ml = asArray(json['musiclist']);
      const tracks: Track[] = [];
      for (const it of ml) {
        const t = buildKuwoTrack(asObject(it));
        if (t !== null) {
          tracks.push(t);
        }
      }
      return await SearchCatalog.fillKuwoCovers(tracks);
    } catch (e) {
      return [];
    }
  }
}

class NetEaseBoard extends BoardService {
  constructor() {
    super();
    this.source = SourceID.WY;
    this.list = [
      new BoardInfo('wy__19723756', SourceID.WY, '19723756', '飙升榜'),
      new BoardInfo('wy__3779629', SourceID.WY, '3779629', '新歌榜'),
      new BoardInfo('wy__3778678', SourceID.WY, '3778678', '热歌榜'),
      new BoardInfo('wy__2884035', SourceID.WY, '2884035', '原创榜'),
    ];
  }

  async fetchBoards(): Promise<BoardInfo[]> {
    const headers: Record<string, string> = { 'Referer': 'https://music.163.com/' };
    try {
      const json = parseJson(await Http.getText('https://music.163.com/api/toplist', headers));
      if (json === null) {
        return this.list;
      }
      const arr = asArray(json['list']);
      const out: BoardInfo[] = [];
      for (const item of arr) {
        const obj = asObject(item);
        if (obj === null) {
          continue;
        }
        const id = asStr(obj['id']);
        if (id.length === 0) {
          continue;
        }
        const pic = asStr(obj['coverImgUrl']);
        out.push(new BoardInfo(`wy__${id}`, SourceID.WY, id, asStr(obj['name'], '未知')));
        if (pic.length > 0) {
          out[out.length - 1].picURL = pic;
        }
      }
      return out.length > 0 ? out : this.list;
    } catch (e) {
      return this.list;
    }
  }

  async fetchTracks(bangid: string, page: number): Promise<Track[]> {
    const headers: Record<string, string> = { 'Referer': 'https://music.163.com/' };
    try {
      const json = parseJson(await Http.getText(`https://music.163.com/api/playlist/detail?id=${bangid}`, headers));
      if (json === null) {
        return [];
      }
      const result = asObject(json['result']);
      if (result === null) {
        return [];
      }
      const arr = asArray(result['tracks']);
      const tracks: Track[] = [];
      for (const it of arr) {
        const t = buildNetEaseTrack(asObject(it));
        if (t !== null) {
          tracks.push(t);
        }
      }
      return tracks;
    } catch (e) {
      return [];
    }
  }
}

class KugouBoard extends BoardService {
  constructor() {
    super();
    this.source = SourceID.KG;
    this.list = [
      new BoardInfo('kg__8888', SourceID.KG, '8888', 'TOP500'),
      new BoardInfo('kg__6666', SourceID.KG, '6666', '飙升榜'),
      new BoardInfo('kg__23784', SourceID.KG, '23784', '网络红歌榜'),
      new BoardInfo('kg__52144', SourceID.KG, '52144', '抖音热歌榜'),
      new BoardInfo('kg__52767', SourceID.KG, '52767', '快手热歌榜'),
      new BoardInfo('kg__24971', SourceID.KG, '24971', 'DJ热歌榜'),
      new BoardInfo('kg__44412', SourceID.KG, '44412', '说唱先锋榜'),
      new BoardInfo('kg__31308', SourceID.KG, '31308', '内地榜'),
      new BoardInfo('kg__33160', SourceID.KG, '33160', '电音榜'),
      new BoardInfo('kg__33161', SourceID.KG, '33161', '古风新歌榜'),
      new BoardInfo('kg__33165', SourceID.KG, '33165', '粤语金曲榜'),
      new BoardInfo('kg__33166', SourceID.KG, '33166', '欧美金曲榜'),
      new BoardInfo('kg__33163', SourceID.KG, '33163', '影视金曲榜'),
      new BoardInfo('kg__31311', SourceID.KG, '31311', '韩国榜'),
      new BoardInfo('kg__31312', SourceID.KG, '31312', '日本榜'),
    ];
  }

  async fetchBoards(): Promise<BoardInfo[]> {
    const url = 'http://mobilecdnbj.kugou.com/api/v5/rank/list?version=9108&plat=0&showtype=2'
      + '&parentid=0&apiver=6&area_code=1&withsong=1';
    try {
      const json = parseJson(await Http.getText(url));
      if (json === null) {
        return this.list;
      }
      const data = asObject(json['data']);
      if (data === null) {
        return this.list;
      }
      const info = asArray(data['info']);
      const picMap: Map<string, string> = new Map<string, string>();
      for (const it of info) {
        const b = asObject(it);
        if (b === null) {
          continue;
        }
        const bangid = asStr(b['rankid']);
        let raw = asStr(b['imgurl']);
        if (raw.length === 0) {
          raw = asStr(b['img_cover']);
        }
        if (bangid.length > 0 && raw.length > 0) {
          picMap.set(bangid, raw.split('{size}').join('240'));
        }
      }
      return this.list.map((b: BoardInfo): BoardInfo => {
        const pic = picMap.get(b.bangid);
        if (pic !== undefined) {
          b.picURL = pic;
        }
        return b;
      });
    } catch (e) {
      return this.list;
    }
  }

  async fetchTracks(bangid: string, page: number): Promise<Track[]> {
    const url = 'http://mobilecdnbj.kugou.com/api/v3/rank/song?version=9108&ranktype=1&plat=0'
      + `&pagesize=100&area_code=1&page=${page}&rankid=${bangid}&with_res_tag=0&show_portrait_mv=1`;
    try {
      const json = parseJson(await Http.getText(url));
      if (json === null) {
        return [];
      }
      const data = asObject(json['data']);
      if (data === null) {
        return [];
      }
      const info = asArray(data['info']);
      const tracks: Track[] = [];
      for (const it of info) {
        const t = buildKugouRankTrack(asObject(it));
        if (t !== null) {
          tracks.push(t);
        }
      }
      return tracks;
    } catch (e) {
      return [];
    }
  }
}

class QQBoard extends BoardService {
  constructor() {
    super();
    this.source = SourceID.TX;
    this.list = [
      new BoardInfo('tx__4', SourceID.TX, '4', '流行指数榜'),
      new BoardInfo('tx__26', SourceID.TX, '26', '热歌榜'),
      new BoardInfo('tx__27', SourceID.TX, '27', '新歌榜'),
      new BoardInfo('tx__62', SourceID.TX, '62', '飙升榜'),
      new BoardInfo('tx__28', SourceID.TX, '28', '网络歌曲榜'),
      new BoardInfo('tx__60', SourceID.TX, '60', '抖快榜'),
      new BoardInfo('tx__5', SourceID.TX, '5', '内地榜'),
      new BoardInfo('tx__3', SourceID.TX, '3', '欧美榜'),
      new BoardInfo('tx__59', SourceID.TX, '59', '香港地区榜'),
      new BoardInfo('tx__16', SourceID.TX, '16', '韩国榜'),
      new BoardInfo('tx__17', SourceID.TX, '17', '日本榜'),
      new BoardInfo('tx__65', SourceID.TX, '65', '国风热歌榜'),
      new BoardInfo('tx__58', SourceID.TX, '58', '说唱榜'),
      new BoardInfo('tx__29', SourceID.TX, '29', '影视金曲榜'),
      new BoardInfo('tx__63', SourceID.TX, '63', 'DJ舞曲榜'),
    ];
  }

  async fetchBoards(): Promise<BoardInfo[]> {
    const url = 'https://c.y.qq.com/v8/fcg-bin/fcg_myqq_toplist.fcg?g_tk=1928093487&inCharset=utf-8'
      + '&outCharset=utf-8&notice=0&format=json&uin=0&needNewCode=1&platform=h5';
    try {
      const json = parseJson(await Http.getText(url));
      if (json === null) {
        return this.list;
      }
      const data = asObject(json['data']);
      if (data === null) {
        return this.list;
      }
      const topList = asArray(data['topList']);
      const picMap: Map<string, string> = new Map<string, string>();
      for (const it of topList) {
        const b = asObject(it);
        if (b === null) {
          continue;
        }
        const bangid = asStr(b['id']);
        const pic = asStr(b['picUrl']);
        if (bangid.length > 0 && pic.length > 0) {
          picMap.set(bangid, pic);
        }
      }
      return this.list.map((b: BoardInfo): BoardInfo => {
        const pic = picMap.get(b.bangid);
        if (pic !== undefined) {
          b.picURL = pic;
        }
        return b;
      });
    } catch (e) {
      return this.list;
    }
  }

  async fetchTracks(bangid: string, page: number): Promise<Track[]> {
    const param: Record<string, Object> = {
      'topid': asNum(bangid, 0),
      'num': 100,
    };
    const toplist: Record<string, Object> = {
      'module': 'musicToplist.ToplistInfoServer',
      'method': 'GetDetail',
      'param': param,
    };
    const comm: Record<string, Object> = { 'uin': 0, 'format': 'json', 'ct': 20, 'cv': 1859 };
    const payload: Record<string, Object> = { 'toplist': toplist, 'comm': comm };
    try {
      const json = parseJson(await Http.postJson('https://u.y.qq.com/cgi-bin/musicu.fcg', JSON.stringify(payload)));
      if (json === null) {
        return [];
      }
      const block = asObject(json['toplist']);
      if (block === null) {
        return [];
      }
      const data = asObject(block['data']);
      if (data === null) {
        return [];
      }
      const songs = asArray(data['songInfoList']);
      const tracks: Track[] = [];
      for (const it of songs) {
        const t = buildQqTrack(asObject(it));
        if (t !== null) {
          tracks.push(t);
        }
      }
      return tracks;
    } catch (e) {
      return [];
    }
  }
}

/** 网易云榜单 / 歌单通用的歌曲构造 */
export function buildNetEaseTrack(d: Record<string, Object> | null): Track | null {
  if (d === null || isNetEaseVip(d)) {
    return null;
  }
  const id = asStr(d['id']);
  if (id.length === 0) {
    return null;
  }
  const artists = asArray(d['artists']);
  const names: string[] = [];
  for (const a of artists) {
    const obj = asObject(a);
    if (obj === null) {
      continue;
    }
    const n = asStr(obj['name']);
    if (n.length > 0) {
      names.push(n);
    }
  }
  const qs: Quality[] = [Quality.K128];
  if (asObject(d['hMusic']) !== null) {
    qs.push(Quality.K320);
  }
  if (asObject(d['sqMusic']) !== null) {
    qs.push(Quality.FLAC);
  }
  if (asObject(d['hrMusic']) !== null) {
    qs.push(Quality.HIRES);
  }
  const t = new Track(Track.makeID(SourceID.WY, id), asStr(d['name'], '未知'),
    names.join(' / '), SourceID.WY, id);
  if (t.singer.length === 0) {
    t.singer = '未知歌手';
  }
  const album = asObject(d['album']);
  if (album !== null) {
    const an = asStr(album['name']);
    t.albumName = an.length > 0 ? an : null;
    const aid = asStr(album['id']);
    t.albumId = aid.length > 0 ? aid : null;
    const pic = asStr(album['picUrl']);
    t.picURL = pic.length > 0 ? pic : null;
  }
  const durMs = asNum(d['duration'], 0);
  t.duration = durMs > 0 ? Math.floor(durMs / 1000) : null;
  t.qualities = qs;
  const mvId = asNum(d['mvid'], 0);
  if (mvId > 0) {
    t.extras['mvId'] = `${mvId}`;
  }
  return t;
}

/** 酷狗榜单歌曲构造 */
function buildKugouRankTrack(d: Record<string, Object> | null): Track | null {
  if (d === null || isKugouVip(d)) {
    return null;
  }
  const hash = asStr(d['hash']);
  if (hash.length === 0) {
    return null;
  }
  let audioId = asStr(d['audio_id']);
  if (audioId.length === 0) {
    audioId = hash;
  }
  const authors = asArray(d['authors']);
  const names: string[] = [];
  for (const a of authors) {
    const obj = asObject(a);
    if (obj === null) {
      continue;
    }
    const n = asStr(obj['author_name']);
    if (n.length > 0) {
      names.push(n);
    }
  }
  const qs: Quality[] = [];
  if (asNum(d['filesize'], 0) !== 0) {
    qs.push(Quality.K128);
  }
  if (asNum(d['320filesize'], 0) !== 0) {
    qs.push(Quality.K320);
  }
  if (asNum(d['sqfilesize'], 0) !== 0) {
    qs.push(Quality.FLAC);
  }
  if (asNum(d['filesize_high'], 0) !== 0) {
    qs.push(Quality.FLAC24);
  }
  if (qs.length === 0) {
    qs.push(Quality.K128);
  }
  const t = new Track(Track.makeID(SourceID.KG, audioId), decodeKuwo(asStr(d['songname'], '未知')),
    names.join('、'), SourceID.KG, audioId);
  if (t.singer.length === 0) {
    t.singer = '未知歌手';
  }
  const remark = decodeKuwo(asStr(d['remark']));
  t.albumName = remark.length > 0 ? remark : null;
  const albumId = asStr(d['album_id']);
  t.albumId = albumId.length > 0 ? albumId : null;
  const dur = asNum(d['duration'], 0);
  t.duration = dur > 0 ? Math.floor(dur) : null;
  if (authors.length > 0) {
    const first = asObject(authors[0]);
    if (first !== null) {
      const avatar = asStr(first['sizable_avatar']).split('{size}').join('150');
      t.picURL = avatar.length > 0 ? avatar : null;
    }
  }
  t.qualities = qs;
  t.extras['hash'] = hash;
  if (albumId.length > 0) {
    t.extras['albumId'] = albumId;
  }
  const mvHash = asStr(d['mvhash']);
  if (mvHash.length > 0) {
    t.extras['mvId'] = mvHash;
  }
  return t;
}

/** QQ 榜单 / 歌单通用的歌曲构造 */
export function buildQqTrack(d: Record<string, Object> | null): Track | null {
  if (d === null || isQqVip(d)) {
    return null;
  }
  const mid = asStr(d['mid']);
  if (mid.length === 0) {
    return null;
  }
  const singers = asArray(d['singer']);
  const names: string[] = [];
  for (const s of singers) {
    const obj = asObject(s);
    if (obj === null) {
      continue;
    }
    const n = asStr(obj['name']);
    if (n.length > 0) {
      names.push(n);
    }
  }
  const album = asObject(d['album']);
  const albumMid = album !== null ? asStr(album['mid']) : '';
  const file = asObject(d['file']);
  const qs: Quality[] = [];
  if (file !== null) {
    if (asNum(file['size_128mp3'], 0) > 0) {
      qs.push(Quality.K128);
    }
    if (asNum(file['size_320mp3'], 0) > 0) {
      qs.push(Quality.K320);
    }
    if (asNum(file['size_flac'], 0) > 0) {
      qs.push(Quality.FLAC);
    }
    if (asNum(file['size_hires'], 0) > 0) {
      qs.push(Quality.FLAC24);
    }
  }
  if (qs.length === 0) {
    qs.push(Quality.K128);
  }
  let name = asStr(d['name']);
  if (name.length === 0) {
    name = asStr(d['title'], '未知');
  }
  const t = new Track(Track.makeID(SourceID.TX, mid), name, names.join(' / '), SourceID.TX, mid);
  if (t.singer.length === 0) {
    t.singer = '未知';
  }
  if (album !== null) {
    const an = asStr(album['name']);
    t.albumName = an.length > 0 ? an : null;
    const aid = asStr(album['id']);
    t.albumId = aid.length > 0 ? aid : null;
  }
  if (albumMid.length > 0) {
    t.picURL = `https://y.gtimg.cn/music/photo_new/T002R300x300M000${albumMid}.jpg`;
    t.extras['albumMid'] = albumMid;
  }
  const dur = asNum(d['interval'], 0);
  t.duration = dur > 0 ? Math.floor(dur) : null;
  t.qualities = qs;
  if (file !== null) {
    const mediaMid = asStr(file['media_mid']);
    if (mediaMid.length > 0) {
      t.extras['strMediaMid'] = mediaMid;
    }
  }
  const songId = asStr(d['id']);
  if (songId.length > 0) {
    t.extras['songId'] = songId;
  }
  const mvObj = asObject(d['mv']);
  if (mvObj !== null) {
    const vid = asStr(mvObj['vid']);
    if (vid.length > 0) {
      t.extras['mvId'] = vid;
    }
  } else {
    const mvStr = asStr(d['mv']);
    if (mvStr.length > 0) {
      t.extras['mvId'] = mvStr;
    }
  }
  return t;
}

export class Boards {
  private static services: BoardService[] = [
    new KuwoBoard(), new NetEaseBoard(), new KugouBoard(), new QQBoard(),
  ];

  static serviceFor(source: SourceID): BoardService | null {
    for (const svc of Boards.services) {
      if (svc.source === source) {
        return svc;
      }
    }
    return null;
  }
}
