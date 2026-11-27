import { Http, urlEncode } from '../common/Http';
import { asArray, asBool, asNum, asObject, asStr, decodeHtmlEntities, KuwoTolerantJSON } from '../common/Json';
import { Quality, SourceID, Track } from '../model/Core';
import { isKugouVip, isKuwoTrial, isNetEaseVip, isQqVip } from './PayFilter';
import { NetEaseAuth } from './NetEaseAuth';

/**
 * 多平台聚合搜索，走各平台公开接口（对应原项目 source/catalog/SearchCatalog.kt）。
 * 咪咕未注册：其搜索接口需要手机号绑定的登录态，搜到的歌基本放不出来。
 */
export class Catalogs {
  /** 单平台搜索 */
  static async search(source: SourceID, keyword: string, page: number): Promise<Track[]> {
    try {
      if (source === SourceID.KW) {
        return await SearchCatalog.searchKuwo(keyword, page);
      }
      if (source === SourceID.KG) {
        return await SearchCatalog.searchKugou(keyword, page);
      }
      if (source === SourceID.WY) {
        return await SearchCatalog.searchNetEase(keyword, page);
      }
      if (source === SourceID.TX) {
        return await SearchCatalog.searchQQ(keyword, page);
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  /** 全平台搜索并按 kw → wy → kg → tx 轮流交错 */
  static async searchAll(keyword: string, page: number = 1): Promise<Track[]> {
    const order: SourceID[] = [SourceID.KW, SourceID.WY, SourceID.KG, SourceID.TX];
    const results = await Promise.all(order.map((s: SourceID) => Catalogs.search(s, keyword, page)));
    const groups: Map<SourceID, Track[]> = new Map<SourceID, Track[]>();
    for (let i = 0; i < order.length; i++) {
      groups.set(order[i], results[i]);
    }
    return Catalogs.interleave(groups);
  }

  private static interleave(groups: Map<SourceID, Track[]>): Track[] {
    const order: SourceID[] = [SourceID.KW, SourceID.WY, SourceID.KG, SourceID.TX];
    const idxMap: Map<SourceID, number> = new Map<SourceID, number>();
    order.forEach((s: SourceID) => idxMap.set(s, 0));
    const out: Track[] = [];
    let going = true;
    while (going) {
      going = false;
      for (const s of order) {
        const list = groups.get(s);
        if (list === undefined) {
          continue;
        }
        const i = idxMap.get(s) ?? 0;
        if (i < list.length) {
          out.push(list[i]);
          idxMap.set(s, i + 1);
          going = true;
        }
      }
    }
    return out;
  }
}

const MINFO_REGEX: RegExp = new RegExp('level:(\\w+),bitrate:(\\d+),format:(\\w+),size:([\\w.]+)');

export class SearchCatalog {
  // ── 酷我 ──────────────────────────────────────────────
  static async searchKuwo(keyword: string, page: number): Promise<Track[]> {
    const url = `http://search.kuwo.cn/r.s?client=kt&all=${urlEncode(keyword)}&pn=${page - 1}&rn=30&uid=794762570`
      + '&ver=kwplayer_ar_9.2.2.1&vipver=1&show_copyright_off=1&newver=1&ft=music&cluster=0'
      + '&strategy=2012&encoding=utf8&rformat=json&vermerge=1&mobi=1&issubtitle=1';
    const text = await Http.getText(url, { 'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15' });
    const abslist = KuwoTolerantJSON.array(text, 'abslist');
    const tracks: Track[] = [];
    for (const item of abslist) {
      const t = SearchCatalog.buildKuwo(item);
      if (t !== null) {
        tracks.push(t);
      }
    }
    return await SearchCatalog.fillKuwoCovers(tracks);
  }

  private static buildKuwo(d: Object | null): Track | null {
    const obj = asObject(d);
    if (obj === null || isKuwoTrial(obj)) {
      return null;
    }
    const songmid = asStr(obj['MUSICRID']).split('MUSIC_').join('');
    if (songmid.length === 0) {
      return null;
    }
    const qs: Quality[] = [];
    const minfo = asStr(obj['N_MINFO']);
    for (const chunk of minfo.split(';')) {
      const m = MINFO_REGEX.exec(chunk);
      if (m !== null && m.length > 2) {
        const br = m[2];
        if (br === '4000') {
          qs.push(Quality.FLAC24);
        } else if (br === '2000') {
          qs.push(Quality.FLAC);
        } else if (br === '320') {
          qs.push(Quality.K320);
        } else if (br === '128') {
          qs.push(Quality.K128);
        }
      }
    }
    if (qs.length === 0) {
      qs.push(Quality.K128);
    }
    const t = new Track(
      Track.makeID(SourceID.KW, songmid),
      SearchCatalog.decodeKuwo(asStr(obj['SONGNAME'], '未知')),
      SearchCatalog.decodeKuwo(asStr(obj['ARTIST'])).split('&').join('、'),
      SourceID.KW,
      songmid,
    );
    if (t.singer.length === 0) {
      t.singer = '未知歌手';
    }
    const album = SearchCatalog.decodeKuwo(asStr(obj['ALBUM']));
    t.albumName = album.length > 0 ? album : null;
    const albumId = SearchCatalog.decodeKuwo(asStr(obj['ALBUMID']));
    t.albumId = albumId.length > 0 ? albumId : null;
    const dur = asNum(obj['DURATION'], 0);
    t.duration = dur > 0 ? Math.floor(dur) : null;
    t.qualities = qs;
    if (asStr(obj['MVFLAG']) === '1') {
      t.extras['mvId'] = songmid;
    }
    return t;
  }

  private static decodeKuwo(s: string): string {
    return s.split('&nbsp;').join(' ').split('&amp;').join('&');
  }

  /** 酷我搜索不返回封面，用 artistpicserver 补 */
  static async fillKuwoCovers(tracks: Track[]): Promise<Track[]> {
    const need = tracks.filter((t: Track) => t.picURL === null || t.picURL.length === 0);
    if (need.length === 0) {
      return tracks;
    }
    const chunkSize = 8;
    for (let i = 0; i < need.length; i += chunkSize) {
      const chunk = need.slice(i, i + chunkSize);
      await Promise.all(chunk.map(async (t: Track) => {
        try {
          const url = `http://artistpicserver.kuwo.cn/pic.web?corp=kuwo&type=rid_pic&pictype=500&size=500&rid=${t.songmid}`;
          const pic = (await Http.getText(url)).trim();
          if (pic.indexOf('http') === 0) {
            t.picURL = pic;
          }
        } catch (e) {
          // 封面失败不影响搜索结果
        }
      }));
    }
    return tracks;
  }

  // ── 酷狗 ──────────────────────────────────────────────
  static async searchKugou(keyword: string, page: number): Promise<Track[]> {
    const url = `https://songsearch.kugou.com/song_search_v2?keyword=${urlEncode(keyword)}&page=${page}`
      + '&pagesize=30&userid=0&clientver=&platform=WebFilter&filter=2&iscorrection=1&privilege_filter=0&area_code=1';
    const json = asObject(JSON.parse(await Http.getText(url)) as Object);
    if (json === null) {
      return [];
    }
    const data = asObject(json['data']);
    if (data === null) {
      return [];
    }
    const items = asArray(data['lists']);
    const seen: string[] = [];
    const out: Track[] = [];
    for (const item of items) {
      const obj = asObject(item);
      if (obj === null) {
        continue;
      }
      const hash = asStr(obj['FileHash']);
      if (hash.length > 0 && !seen.includes(hash)) {
        seen.push(hash);
        const t = SearchCatalog.buildKugou(obj);
        if (t !== null) {
          out.push(t);
        }
      }
      const grp = asArray(obj['Grp']);
      for (const sub of grp) {
        const s = asObject(sub);
        if (s === null) {
          continue;
        }
        const h = asStr(s['FileHash']);
        if (h.length > 0 && !seen.includes(h)) {
          seen.push(h);
          const t = SearchCatalog.buildKugou(s);
          if (t !== null) {
            out.push(t);
          }
        }
      }
    }
    return out;
  }

  private static buildKugou(d: Record<string, Object>): Track | null {
    const hash = asStr(d['FileHash']);
    if (hash.length === 0 || isKugouVip(d)) {
      return null;
    }
    const qs: Quality[] = [];
    if (asNum(d['FileSize'], 0) !== 0) {
      qs.push(Quality.K128);
    }
    if (asNum(d['HQFileSize'], 0) !== 0) {
      qs.push(Quality.K320);
    }
    if (asNum(d['SQFileSize'], 0) !== 0) {
      qs.push(Quality.FLAC);
    }
    if (asNum(d['ResFileSize'], 0) !== 0) {
      qs.push(Quality.FLAC24);
    }
    if (qs.length === 0) {
      qs.push(Quality.K128);
    }
    const audioIdObj = d['Audioid'];
    let songmid = hash;
    if (audioIdObj !== undefined && audioIdObj !== null) {
      songmid = asStr(audioIdObj, hash);
      if (songmid.length === 0) {
        songmid = hash;
      }
    }
    const albumIdRaw = d['AlbumID'];
    const albumId = albumIdRaw === undefined || albumIdRaw === null ? '' : asStr(albumIdRaw);
    const t = new Track(
      Track.makeID(SourceID.KG, songmid),
      SearchCatalog.stripEm(asStr(d['SongName'], '未知')),
      SearchCatalog.stripEm(asStr(d['SingerName'])),
      SourceID.KG,
      songmid,
    );
    if (t.singer.length === 0) {
      t.singer = '未知歌手';
    }
    const albumName = SearchCatalog.stripEm(asStr(d['AlbumName']));
    t.albumName = albumName.length > 0 ? albumName : null;
    t.albumId = albumId.length > 0 ? albumId : null;
    const dur = asNum(d['Duration'], 0);
    t.duration = dur > 0 ? Math.floor(dur) : null;
    const img = asStr(d['Image']).split('{size}').join('240');
    t.picURL = img.length > 0 ? img : null;
    t.qualities = qs;
    t.extras['hash'] = hash;
    if (albumId.length > 0) {
      t.extras['albumId'] = albumId;
    }
    const mvHash = asStr(d['MvHash']);
    if (mvHash.length > 0) {
      t.extras['mvId'] = mvHash;
    }
    return t;
  }

  private static stripEm(s: string): string {
    return s.split('<em>').join('').split('</em>').join('');
  }

  // ── 网易云 ────────────────────────────────────────────
  static async searchNetEase(keyword: string, page: number): Promise<Track[]> {
    const offset = (page - 1) * 30;
    const body = `s=${urlEncode(keyword)}&type=1&offset=${offset}&limit=30`;
    const text = await Http.postForm('https://music.163.com/api/search/get', body,
      { 'Referer': 'https://music.163.com/', 'Cookie': NetEaseAuth.eapiCookie() });
    const json = asObject(JSON.parse(text) as Object);
    if (json === null) {
      return [];
    }
    const result = asObject(json['result']);
    if (result === null) {
      return [];
    }
    const songs = asArray(result['songs']);
    const tracks: Track[] = [];
    for (const s of songs) {
      const t = SearchCatalog.buildNetEase(asObject(s));
      if (t !== null) {
        tracks.push(t);
      }
    }
    return await SearchCatalog.enrichNetEase(tracks);
  }

  /** /api/search/get 不返回 hMusic/sqMusic/hrMusic，mvid 恒为 0，批量查一次 song/detail 补齐 */
  private static async enrichNetEase(tracks: Track[]): Promise<Track[]> {
    if (tracks.length === 0) {
      return tracks;
    }
    const idList = tracks.map((t: Track) => t.songmid).join(',');
    const ids = urlEncode(`[${idList}]`);
    try {
      const text = await Http.getText(`https://music.163.com/api/song/detail/?ids=${ids}`,
        { 'Referer': 'https://music.163.com/' });
      const json = asObject(JSON.parse(text) as Object);
      if (json === null) {
        return tracks;
      }
      const songs = asArray(json['songs']);
      const lookup: Map<string, Track> = new Map<string, Track>();
      for (const s of songs) {
        const obj = asObject(s);
        if (obj === null) {
          continue;
        }
        const id = asStr(obj['id']);
        if (id.length === 0) {
          continue;
        }
        // 网易语义：hMusic=320k，sqMusic=FLAC 16/44，hrMusic=Hi-Res 24bit
        const qs: Quality[] = [Quality.K128];
        if (asObject(obj['hMusic']) !== null) {
          qs.push(Quality.K320);
        }
        if (asObject(obj['sqMusic']) !== null) {
          qs.push(Quality.FLAC);
        }
        if (asObject(obj['hrMusic']) !== null) {
          qs.push(Quality.HIRES);
        }
        const t = new Track('', '', '', SourceID.WY, id);
        t.qualities = qs;
        const album = asObject(obj['album']);
        if (album !== null) {
          const pic = asStr(album['picUrl']);
          t.picURL = pic.length > 0 ? pic : null;
        }
        const mvId = asNum(obj['mvid'], 0);
        if (mvId > 0) {
          t.extras['mvId'] = `${mvId}`;
        }
        lookup.set(id, t);
      }
      for (const t of tracks) {
        const d = lookup.get(t.songmid);
        if (d === undefined) {
          continue;
        }
        if (d.picURL !== null) {
          t.picURL = d.picURL;
        }
        t.qualities = d.qualities;
        const mv = d.extras['mvId'];
        if (mv !== undefined) {
          t.extras['mvId'] = mv;
        }
      }
      return tracks;
    } catch (e) {
      return tracks;
    }
  }

  private static buildNetEase(d: Record<string, Object> | null): Track | null {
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
    const album = asObject(d['album']);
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
    const mvid = asNum(d['mvid'], 0);
    if (mvid > 0) {
      t.extras['mvId'] = `${mvid}`;
    }
    return t;
  }

  // ── QQ 音乐 ───────────────────────────────────────────
  static async searchQQ(keyword: string, page: number): Promise<Track[]> {
    const param: Record<string, Object> = {
      'query': keyword,
      'num_per_page': 30,
      'page_num': page,
      'search_type': 0,
      'grp': 0,
      'nqc_flag': 0,
    };
    const req: Record<string, Object> = {
      'module': 'music.search.SearchCgiService',
      'method': 'DoSearchForQQMusicLite',
      'param': param,
    };
    const payload: Record<string, Object> = { 'req': req };
    const text = await Http.postJson('https://u.y.qq.com/cgi-bin/musicu.fcg', JSON.stringify(payload),
      { 'Referer': 'https://y.qq.com/' });
    const json = asObject(JSON.parse(text) as Object);
    if (json === null) {
      return [];
    }
    const reqObj = asObject(json['req']);
    const dataObj = reqObj === null ? null : asObject(reqObj['data']);
    const body = dataObj === null ? null : asObject(dataObj['body']);
    if (body === null) {
      return [];
    }
    const songs = asArray(body['item_song']);
    const out: Track[] = [];
    for (const s of songs) {
      const t = SearchCatalog.buildQQ(asObject(s));
      if (t !== null) {
        out.push(t);
      }
    }
    return out;
  }

  private static buildQQ(d: Record<string, Object> | null): Track | null {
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
    const t = new Track(Track.makeID(SourceID.TX, mid), asStr(d['name'], '未知'),
      names.join(' / '), SourceID.TX, mid);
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
    const mv = asObject(d['mv']);
    if (mv !== null) {
      const vid = asStr(mv['vid']);
      if (vid.length > 0) {
        t.extras['mvId'] = vid;
      }
    }
    return t;
  }
}
