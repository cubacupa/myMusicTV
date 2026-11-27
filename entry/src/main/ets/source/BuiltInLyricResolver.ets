import { util } from '@kit.ArkTS';
import { Http, urlEncode } from '../common/Http';
import { asArray, asNum, asObject, asStr } from '../common/Json';
import { SourceID, Track } from '../model/Core';

export class RawLyric {
  lyric: string = '';
  translation: string | null = null;
}

/**
 * 各平台直连歌词接口（对应原项目 BuiltInLyricResolver）。
 * 只走最简单的接口，酷狗 krc 解密不做。
 */
export class BuiltInLyricResolver {
  private static readonly UA_IOS: string = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)';

  static async fetch(track: Track): Promise<RawLyric | null> {
    try {
      if (track.source === SourceID.KW) {
        return await BuiltInLyricResolver.kuwo(track.songmid);
      }
      if (track.source === SourceID.TX) {
        return await BuiltInLyricResolver.qq(track.songmid);
      }
      if (track.source === SourceID.WY) {
        return await BuiltInLyricResolver.netease(track.songmid);
      }
      if (track.source === SourceID.KG) {
        const hash = track.extras['hash'] ?? track.songmid;
        const durMs = (track.duration ?? 0) * 1000;
        return await BuiltInLyricResolver.kugou(track.name, hash, durMs);
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  private static async kuwo(songmid: string): Promise<RawLyric | null> {
    const text = await Http.getText(`http://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=${songmid}`,
      { 'User-Agent': BuiltInLyricResolver.UA_IOS });
    const json = asObject(JSON.parse(text) as Object);
    if (json === null) {
      return null;
    }
    const data = asObject(json['data']);
    if (data === null) {
      return null;
    }
    const lrclist = asArray(data['lrclist']);
    if (lrclist.length === 0) {
      return null;
    }
    let rebuilt = '';
    for (const item of lrclist) {
      const obj = asObject(item);
      if (obj === null) {
        continue;
      }
      const secs = Number(asStr(obj['time'], '0'));
      if (Number.isNaN(secs)) {
        continue;
      }
      const lineLyric = asStr(obj['lineLyric']);
      const total = Math.floor(secs);
      const m = Math.floor(total / 60);
      const s = total % 60;
      const ms = Math.floor((secs - total) * 100);
      const mm = m < 10 ? `0${m}` : `${m}`;
      const ss = s < 10 ? `0${s}` : `${s}`;
      const xx = ms < 10 ? `0${ms}` : `${ms}`;
      rebuilt += `[${mm}:${ss}.${xx}]${lineLyric}\n`;
    }
    const out = new RawLyric();
    out.lyric = rebuilt;
    return rebuilt.length > 0 ? out : null;
  }

  private static async qq(songmid: string): Promise<RawLyric | null> {
    const text = await Http.getText(
      `https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=${songmid}`
        + '&g_tk=5381&loginUin=0&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&platform=yqq',
      { 'User-Agent': BuiltInLyricResolver.UA_IOS, 'Referer': 'https://y.qq.com/portal/player.html' });
    // QQ 该接口偶尔返回 JSONP 包裹，先剥一层
    let body = text.trim();
    const start = body.indexOf('{');
    const end = body.lastIndexOf('}');
    if (start >= 0 && end > start) {
      body = body.substring(start, end + 1);
    }
    const json = asObject(JSON.parse(body) as Object);
    if (json === null || asNum(json['code'], -1) !== 0) {
      return null;
    }
    const lrc = BuiltInLyricResolver.decodeBase64(asStr(json['lyric']));
    if (lrc === null || lrc.length === 0) {
      return null;
    }
    const out = new RawLyric();
    out.lyric = lrc;
    const transRaw = asStr(json['trans']);
    if (transRaw.length > 0) {
      out.translation = BuiltInLyricResolver.decodeBase64(transRaw);
    }
    return out;
  }

  private static async netease(songmid: string): Promise<RawLyric | null> {
    const text = await Http.getText(
      `https://music.163.com/api/song/lyric?id=${songmid}&lv=1&kv=1&tv=-1`,
      { 'User-Agent': BuiltInLyricResolver.UA_IOS, 'Referer': 'https://music.163.com/' });
    const json = asObject(JSON.parse(text) as Object);
    if (json === null) {
      return null;
    }
    const lrcObj = asObject(json['lrc']);
    const lyric = lrcObj === null ? '' : asStr(lrcObj['lyric']);
    if (lyric.length === 0) {
      return null;
    }
    const out = new RawLyric();
    out.lyric = lyric;
    const tObj = asObject(json['tlyric']);
    if (tObj !== null) {
      const t = asStr(tObj['lyric']);
      out.translation = t.length > 0 ? t : null;
    }
    return out;
  }

  private static async kugou(name: string, hash: string, durationMs: number): Promise<RawLyric | null> {
    const headers: Record<string, string> = {
      'KG-RC': '1',
      'KG-THash': 'expand_search_manager.cpp:852736169:451',
      'User-Agent': 'KuGou2012-9020-ExpandSearchManager',
    };
    const searchUrl = `http://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=${urlEncode(name)}`
      + `&hash=${hash}&timelength=${durationMs}&lrctxt=1`;
    const sJson = asObject(JSON.parse(await Http.getText(searchUrl, headers)) as Object);
    if (sJson === null) {
      return null;
    }
    const candidates = asArray(sJson['candidates']);
    if (candidates.length === 0) {
      return null;
    }
    const first = asObject(candidates[0]);
    if (first === null) {
      return null;
    }
    const id = asStr(first['id']);
    const accessKey = asStr(first['accesskey']);
    if (id.length === 0 || accessKey.length === 0) {
      return null;
    }
    const dlUrl = `http://lyrics.kugou.com/download?ver=1&client=pc&id=${id}&accesskey=${accessKey}&fmt=lrc&charset=utf8`;
    const dJson = asObject(JSON.parse(await Http.getText(dlUrl, headers)) as Object);
    if (dJson === null) {
      return null;
    }
    if (asNum(dJson['status'], 0) !== 200 || asStr(dJson['fmt']) !== 'lrc') {
      return null;
    }
    const lrc = BuiltInLyricResolver.decodeBase64(asStr(dJson['content']));
    if (lrc === null || lrc.length === 0) {
      return null;
    }
    const out = new RawLyric();
    out.lyric = lrc;
    return out;
  }

  private static decodeBase64(b64: string): string | null {
    if (b64.length === 0) {
      return null;
    }
    try {
      const helper = new util.Base64Helper();
      const bytes = helper.decodeSync(b64);
      const decoder = util.TextDecoder.create('utf-8');
      const s = decoder.decodeToString(bytes);
      return s.length > 0 ? s : null;
    } catch (e) {
      return null;
    }
  }
}
