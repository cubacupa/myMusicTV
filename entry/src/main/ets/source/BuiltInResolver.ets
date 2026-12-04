import { Http } from '../common/Http';
import { asNum, asObject, asStr } from '../common/Json';
import { Quality, SourceID, Track } from '../model/Core';
import { NetEaseEapi, NetEaseUrlResult } from './NetEaseEapi';

export class ResolveException extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ResolveException';
  }
}

export class ResolvedUrl {
  url: string = '';
  warning: string | null = null;
  /** 服务端实际给到的档位；null 表示与请求档位一致 */
  quality: Quality | null = null;

  constructor(url: string, warning: string | null = null, quality: Quality | null = null) {
    this.url = url;
    this.warning = warning;
    this.quality = quality;
  }
}

/**
 * 内置直连（对应原项目 BuiltInResolver 的兜底角色）。
 *
 * 现在只有网易云能真正出地址：走 eapi 加密接口。
 * 酷我的 convert_url3 对未授权请求只返回 DRM 占位音频（181KB 提示音），
 * 因此酷我/酷狗/QQ 一律按「歌名+歌手」到网易云反查，退化成跨源播放。
 */
export class BuiltInResolver {
  private static readonly KUWO_DRM_PLACEHOLDERS: string[] = ['588957081.mp3'];

  static async resolve(track: Track, quality: Quality): Promise<ResolvedUrl> {
    if (track.source === SourceID.WY) {
      return await BuiltInResolver.resolveNetEase(track.songmid, quality);
    }
    if (track.source === SourceID.KW) {
      const kw = await BuiltInResolver.tryKuwo(track.songmid, quality);
      if (kw !== null) {
        return kw;
      }
    }
    return await BuiltInResolver.resolveViaNetEaseSearch(track, quality);
  }

  // ── 网易云 ────────────────────────────────────────────
  private static async resolveNetEase(songId: string, quality: Quality): Promise<ResolvedUrl> {
    if (songId.length === 0) {
      throw new ResolveException('缺少网易云歌曲 ID');
    }
    const r: NetEaseUrlResult | null = await NetEaseEapi.songUrl(songId, quality);
    if (r === null) {
      throw new ResolveException('网易云没有返回可用地址，可能已下架或独家版权');
    }
    const actual = NetEaseEapi.qualityOf(r.level, r.br);
    let warning: string | null = null;
    if (r.trial) {
      warning = 'VIP 歌曲，只有试听片段';
    } else if (actual === Quality.K128 && quality !== Quality.K128) {
      warning = '音源只返回标准音质（会员到期或版权限制）';
    }
    return new ResolvedUrl(r.url, warning, actual);
  }

  private static async resolveViaNetEaseSearch(track: Track, quality: Quality): Promise<ResolvedUrl> {
    const id = await NetEaseEapi.lookupSongId(track.name, track.singer);
    if (id.length === 0) {
      throw new ResolveException('网易云也没找到这首歌');
    }
    return await BuiltInResolver.resolveNetEase(id, quality);
  }

  // ── 酷我（基本已废，仅在有真实地址时采用）─────────────
  private static kuwoBR(q: Quality): string {
    if (q === Quality.K128) {
      return '128kmp3';
    }
    if (q === Quality.K320) {
      return '320kmp3';
    }
    if (q === Quality.FLAC) {
      return '2000kflac';
    }
    return '4000khires';
  }

  private static async tryKuwo(songmid: string, quality: Quality): Promise<ResolvedUrl | null> {
    const preferred = BuiltInResolver.kuwoBR(quality);
    for (const br of BuiltInResolver.orderedKuwoBRs(preferred)) {
      const u = await BuiltInResolver.kuwoConvertUrl3(songmid, br);
      if (u !== null && u.length > 0 && !BuiltInResolver.isKuwoDrmPlaceholder(u)) {
        return new ResolvedUrl(u);
      }
    }
    return null;
  }

  private static orderedKuwoBRs(br: string): string[] {
    const cascade: string[] = ['4000khires', '2000kflac', '320kmp3', '128kmp3'];
    const idx = cascade.indexOf(br);
    if (idx < 0) {
      return [br].concat(cascade);
    }
    return cascade.slice(idx).concat(cascade.slice(0, idx));
  }

  private static async kuwoConvertUrl3(songmid: string, br: string): Promise<string | null> {
    try {
      const url = `http://antiserver.kuwo.cn/anti.s?type=convert_url3&format=mp3&response=url&rid=${songmid}&br=${br}`;
      const json = asObject(JSON.parse(await Http.getText(url)) as Object);
      if (json === null) {
        return null;
      }
      if (asNum(json['code'], 200) !== 200) {
        return null;
      }
      const u = asStr(json['url']);
      return u.length > 0 ? u : null;
    } catch (e) {
      return null;
    }
  }

  private static isKuwoDrmPlaceholder(url: string): boolean {
    const afterSlash = url.substring(url.lastIndexOf('/') + 1);
    const name = afterSlash.split('?')[0];
    return BuiltInResolver.KUWO_DRM_PLACEHOLDERS.includes(name);
  }
}
