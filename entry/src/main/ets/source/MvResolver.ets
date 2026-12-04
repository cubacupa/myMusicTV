import { Http } from '../common/Http';
import { asArray, asNum, asObject, asStr } from '../common/Json';
import { SourceID, Track } from '../model/Core';

/** 解析出的 MV 播放地址 */
export class MvInfo {
  url: string = '';
  quality: string = '';
  pageUrl: string = '';
}

/**
 * MV 地址解析，对齐原项目 source/catalog/MvResolver.kt。
 * 列表阶段已把各平台 MV 标识写进 track.extras['mvId']：
 *   酷我 rid / 网易云 mvid / 酷狗 mvhash / QQ mv.vid。
 * 这里只负责把标识换成可播放的 mp4 直链。
 */
export class MvResolver {
  static async resolve(track: Track): Promise<MvInfo | null> {
    try {
      if (track.source === SourceID.KW) {
        return await MvResolver.kuwo(track);
      }
      if (track.source === SourceID.WY) {
        return await MvResolver.netEase(track);
      }
      if (track.source === SourceID.KG) {
        return await MvResolver.kugou(track);
      }
      if (track.source === SourceID.TX) {
        return await MvResolver.qq(track);
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  // ── 酷我 ────────────────────────────────────────────────
  /** anti.s 有时返回 DRM 占位 mp3（「仅在酷我音乐手机端播放」），按后缀拒绝 */
  private static async kuwo(track: Track): Promise<MvInfo | null> {
    const mvId = (track.extras['mvId'] ?? '').length > 0 ? track.extras['mvId'] : track.songmid;
    if (mvId.length === 0) {
      return null;
    }
    const text = await Http.getText(
      `http://antiserver.kuwo.cn/anti.s?type=convert_url&rid=MV_${mvId}&format=mp4&response=url`,
      { 'User-Agent': 'okhttp/3.10.0' });
    const url = text.trim();
    if (!url.startsWith('http')) {
      return null;
    }
    const tail = url.substring(url.lastIndexOf('/') + 1).split('?')[0].toLowerCase();
    if (tail.endsWith('.mp3') || tail === '588957081.mp3' || tail === '588957081.mp4') {
      return null;
    }
    const out = new MvInfo();
    out.url = url;
    out.quality = 'mp4';
    out.pageUrl = `http://www.kuwo.cn/mvplay/${mvId}`;
    return out;
  }

  // ── 网易云 ──────────────────────────────────────────────
  private static async netEase(track: Track): Promise<MvInfo | null> {
    const headers: Record<string, string> = {
      'Referer': 'https://music.163.com/',
      'Origin': 'https://music.163.com',
    };
    let mvId = track.extras['mvId'] ?? '';
    if (mvId.length === 0 || mvId === '0') {
      const detail = JSON.parse(
        await Http.getText(`https://music.163.com/api/song/detail?ids=[${track.songmid}]`, headers)) as Object;
      const songs = asArray(asObject(detail)?.['songs']);
      if (songs.length === 0) {
        return null;
      }
      const mvid = asNum(asObject(songs[0])?.['mvid'], 0);
      if (mvid <= 0) {
        return null;
      }
      mvId = `${mvid}`;
    }
    const body = JSON.parse(
      await Http.getText(`https://music.163.com/api/mv/detail?id=${mvId}&type=mp4`, headers)) as Object;
    const root = asObject(body);
    if (asNum(root?.['code'], 0) !== 200) {
      return null;
    }
    const brs = asObject(asObject(root?.['data'])?.['brs']);
    if (brs === null) {
      return null;
    }
    let best = '';
    let bestTier = -1;
    for (const k of Object.keys(brs)) {
      const u = asStr(brs[k]);
      const tier = Number(k);
      if (u.length > 0 && (Number.isNaN(tier) || tier >= bestTier)) {
        best = u;
        bestTier = Number.isNaN(tier) ? bestTier : tier;
      }
    }
    if (best.length === 0) {
      return null;
    }
    const out = new MvInfo();
    out.url = best;
    out.quality = bestTier > 0 ? `${bestTier}p` : 'mp4';
    out.pageUrl = `https://music.163.com/#/mv?id=${mvId}`;
    return out;
  }

  // ── 酷狗 ────────────────────────────────────────────────
  private static async kugou(track: Track): Promise<MvInfo | null> {
    const mvHash = track.extras['mvId'] ?? '';
    if (mvHash.length === 0) {
      return null;
    }
    const body = JSON.parse(
      await Http.getText(`https://m.kugou.com/app/i/mv.php?cmd=100&hash=${mvHash}`)) as Object;
    const root = asObject(body);
    const data = asObject(root?.['mvdata']) ?? asObject(root?.['data']) ?? root;
    if (data === null) {
      return null;
    }
    for (const tier of ['uhd', 'rq', 'sq', 'hd', 'sd', 'lq']) {
      const q = asObject(data[tier]);
      if (q === null) {
        continue;
      }
      let u = asStr(q['downurl']);
      if (u.length === 0) {
        u = asStr(q['url']);
      }
      if (u.length > 0) {
        const out = new MvInfo();
        out.url = u;
        out.quality = tier;
        out.pageUrl = `https://www.kugou.com/mvweb/html/mv_${mvHash}.html`;
        return out;
      }
    }
    return null;
  }

  // ── QQ 音乐 ─────────────────────────────────────────────
  /** musicu.fcg 一次请求两个模块：GetMvUrls 取地址、get_video_info_batch 取信息 */
  private static async qq(track: Track): Promise<MvInfo | null> {
    const vid = track.extras['mvId'] ?? '';
    if (vid.length === 0) {
      return null;
    }
    const required: Object[] = [
      'vid', 'type', 'sid', 'cover_pic', 'duration', 'singers', 'new_switch_str',
      'video_pay', 'hint', 'code', 'msg', 'name', 'desc', 'playcnt', 'pubdate', 'isfav',
      'fileid', 'filesize_v2', 'switch_pay_type', 'pay', 'pay_info', 'uploader_headurl',
      'uploader_nick', 'uploader_uin', 'uploader_encuin', 'play_forbid_reason',
    ];
    const mvInfo: Record<string, Object> = {
      'module': 'music.video.VideoData',
      'method': 'get_video_info_batch',
      'param': {
        'vidlist': [vid],
        'required': required,
      } as Record<string, Object>,
    };
    const mvUrl: Record<string, Object> = {
      'module': 'music.stream.MvUrlProxy',
      'method': 'GetMvUrls',
      'param': {
        'vids': [vid],
        'request_type': 10003,
        'addrtype': 3,
        'format': 264,
        'maxFiletype': 60,
      } as Record<string, Object>,
    };
    const payload: Record<string, Object> = {
      'comm': {
        'ct': 6,
        'cv': 0,
        'g_tk': 1646675364,
        'uin': 0,
        'format': 'json',
        'platform': 'yqq',
      } as Record<string, Object>,
      'mvInfo': mvInfo,
      'mvUrl': mvUrl,
    };
    const text = await Http.postJson('https://u.y.qq.com/cgi-bin/musicu.fcg', JSON.stringify(payload),
      { 'Referer': 'https://y.qq.com/', 'User-Agent': 'Mozilla/5.0' });
    const root = asObject(JSON.parse(text) as Object);
    if (root === null) {
      return null;
    }
    const data = asObject(asObject(root['mvUrl'])?.['data']);
    const item = data === null ? null : asObject(data[vid]);
    const mp4 = item === null ? [] : asArray(item['mp4']);
    let bestUrl = '';
    let bestOrder = -1;
    for (const raw of mp4) {
      const m = asObject(raw);
      if (m === null || asNum(m['code'], -1) !== 0) {
        continue;
      }
      let u = '';
      const free = asArray(m['freeflow_url']);
      for (const f of free) {
        const s = asStr(f);
        if (s.length > 0) {
          u = s;
          break;
        }
      }
      if (u.length === 0) {
        const urls = asArray(m['url']);
        const u0 = urls.length > 0 ? asStr(urls[0]) : '';
        const vkey = asStr(m['vkey']);
        const cn = asStr(m['cn']);
        if (u0.length > 0 && vkey.length > 0 && cn.length > 0) {
          u = `${u0}${vkey}/${cn}?fname=${cn}`;
        }
      }
      if (u.length === 0) {
        continue;
      }
      let order = asNum(m['newFileType'], 0);
      if (order === 0) {
        order = asNum(m['filetype'], 0);
      }
      if (order === 0) {
        order = asNum(m['format'], 0);
      }
      if (order > bestOrder) {
        bestOrder = order;
        bestUrl = u;
      }
    }
    if (bestUrl.length === 0) {
      return null;
    }
    const out = new MvInfo();
    out.url = bestUrl;
    out.quality = bestOrder > 0 ? `${bestOrder}` : 'mp4';
    out.pageUrl = `https://y.qq.com/n/ryqq/mv/${vid}`;
    return out;
  }
}
