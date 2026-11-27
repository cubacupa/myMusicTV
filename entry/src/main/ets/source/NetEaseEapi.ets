import { Http } from '../common/Http';
import { asArray, asNum, asObject, asStr } from '../common/Json';
import { Quality, SourceID, Track } from '../model/Core';
import { eapiPost } from './EapiTransport';
import { NetEaseAuth } from './NetEaseAuth';

/** 网易云 eapi 取址；加密与登录态 cookie 见 EapiTransport / NetEaseAuth */
const URL_API: string = '/api/song/enhance/player/url/v1';

/** eapi 取址结果 */
export class NetEaseUrlResult {
  url: string = '';
  /** 实际档位名（standard/higher/exhigh/lossless…） */
  level: string = '';
  br: number = 0;
  size: number = 0;
  /** 仅返回试听片段（VIP 歌曲未登录时的常态） */
  trial: boolean = false;
  fee: number = 0;
}

class UrlPayload {
  ids: string = '';
  level: string = 'exhigh';
  encodeType: string = 'mp3';

  constructor(id: string, level: string, encodeType: string) {
    this.ids = `[${id}]`;
    this.level = level;
    this.encodeType = encodeType;
  }
}

export class NetEaseEapi {
  /** 目录侧档位 → eapi level（匿名请求最高只到 exhigh，服务端会自行回落到实际档位） */
  static levelFor(q: Quality): string {
    if (q === Quality.K128) {
      return 'standard';
    }
    if (q === Quality.FLAC || q === Quality.FLAC24) {
      return 'lossless';
    }
    if (q === Quality.HIRES || q === Quality.ATMOS || q === Quality.ATMOS_PLUS || q === Quality.MASTER) {
      return 'hires';
    }
    return 'exhigh';
  }

  /** 服务端实际档位 → 本地音质枚举 */
  static qualityOf(level: string, br: number): Quality {
    if (level === 'lossless' || level === 'hires' || level === 'jymaster' || level === 'jyeffect') {
      return Quality.FLAC;
    }
    if (br >= 320000 || level === 'exhigh') {
      return Quality.K320;
    }
    if (br >= 190000) {
      return Quality.K320;
    }
    return Quality.K128;
  }

  /** 取播放地址；无版权或取不到返回 null */
  static async songUrl(id: string, quality: Quality): Promise<NetEaseUrlResult | null> {
    const levels: string[] = NetEaseEapi.levelCascade(NetEaseEapi.levelFor(quality));
    for (let i = 0; i < levels.length; i++) {
      const r = await NetEaseEapi.request(id, levels[i]);
      if (r !== null && r.url.length > 0) {
        return r;
      }
    }
    return null;
  }

  /** 高 → 低，最终都会落到 standard */
  private static levelCascade(preferred: string): string[] {
    const all: string[] = ['jymaster', 'hires', 'lossless', 'exhigh', 'higher', 'standard'];
    const idx = all.indexOf(preferred);
    if (idx < 0) {
      return [preferred].concat(all);
    }
    return all.slice(idx);
  }

  private static async request(id: string, level: string): Promise<NetEaseUrlResult | null> {
    try {
      const payload = JSON.stringify(new UrlPayload(id, level, 'mp3'));
      const text = (await eapiPost(URL_API, payload, NetEaseAuth.eapiCookie())).text;
      const json = asObject(JSON.parse(text) as Object);
      if (json === null) {
        return null;
      }
      const arr = asArray(json['data']);
      if (arr.length === 0) {
        return null;
      }
      const d = asObject(arr[0]);
      if (d === null) {
        return null;
      }
      if (asNum(d['code'], 0) !== 200) {
        return null;
      }
      const out = new NetEaseUrlResult();
      out.url = asStr(d['url']);
      out.level = asStr(d['level'], level);
      out.br = asNum(d['br'], 0);
      out.size = asNum(d['size'], 0);
      out.fee = asNum(d['fee'], 0);
      out.trial = asObject(d['freeTrialInfo']) !== null;
      return out.url.length > 0 ? out : null;
    } catch (e) {
      return null;
    }
  }

  /**
   * 按「歌名 + 歌手」在网易云反查 songId，用于播放其它平台搜索到的歌。
   * 找不到合适的返回空串。
   */
  static async lookupSongId(name: string, singer: string): Promise<string> {
    const firstSinger: string = singer.split('/')[0].trim();
    const keyword: string = firstSinger.length > 0 ? `${name} ${firstSinger}` : name;
    try {
      const form = `s=${encodeURIComponent(keyword)}&type=1&offset=0&limit=8`;
      const text = await Http.postForm('https://music.163.com/api/search/get', form,
        { 'Referer': 'https://music.163.com/' });
      const json = asObject(JSON.parse(text) as Object);
      if (json === null) {
        return '';
      }
      const result = asObject(json['result']);
      if (result === null) {
        return '';
      }
      const songs = asArray(result['songs']);
      let fallback: string = '';
      for (const s of songs) {
        const obj = asObject(s);
        if (obj === null) {
          continue;
        }
        const id = asStr(obj['id']);
        if (id.length === 0) {
          continue;
        }
        if (fallback.length === 0) {
          fallback = id;
        }
        const title = asStr(obj['name']);
        if (NetEaseEapi.sameTitle(title, name)) {
          const artists = asArray(obj['artists']);
          if (firstSinger.length === 0 || artists.length === 0) {
            return id;
          }
          for (const a of artists) {
            const ao = asObject(a);
            if (ao !== null && NetEaseEapi.sameTitle(asStr(ao['name']), firstSinger)) {
              return id;
            }
          }
          // 歌名对上但歌手不同，先记着，继续找完全匹配的
          if (fallback.length === 0) {
            fallback = id;
          }
        }
      }
      return fallback;
    } catch (e) {
      return '';
    }
  }

  private static sameTitle(a: string, b: string): boolean {
    const norm = (s: string): string => s.toLowerCase().split(' ').join('').split('　').join('')
      .split('(')[0].split('（')[0].split('<')[0].split('/')[0];
    const x = norm(a);
    const y = norm(b);
    return x.length > 0 && x === y;
  }

  /** 别的平台搜到的歌 → 网易云 Track（用于取址与歌词） */
  static borrowTrack(track: Track, songId: string): Track {
    const t = new Track(track.id, track.name, track.singer, SourceID.WY, songId);
    t.albumName = track.albumName;
    t.picURL = track.picURL;
    t.duration = track.duration;
    t.qualities = [Quality.K128, Quality.K320];
    return t;
  }
}
