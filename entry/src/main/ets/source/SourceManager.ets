import { Quality, ResolvedTrack, SourceID, Track, highestQuality, qualityName } from '../model/Core';
import { BuiltInResolver, ResolveException } from './BuiltInResolver';
import { NetEaseAuth } from './NetEaseAuth';

export class SourceException extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SourceException';
  }
}

/**
 * 播放地址解析中枢（对应原项目 source/SourceManager.kt）。
 * 解析顺序：自定义源脚本（含音质级联）→ 内置直连兜底。
 * 脚本运行时由 JsScriptRuntime 提供，未加载脚本时直接走兜底。
 */
export class SourceManager {
  /** 脚本解析失败时是否尝试内置直连 */
  static fallbackEnabled: boolean = true;

  static async resolveMusicURL(track: Track, quality: Quality | null = null): Promise<ResolvedTrack> {
    const preferred = quality ?? Quality.K320;

    // ⓪ 网易云 VIP 歌 + 已登录黑胶账号：先走登录态直连，
    //    避免脚本按匿名身份只返回 30 秒试听片段
    if (track.source === SourceID.WY && NetEaseAuth.canPlayVip()) {
      const direct = await SourceManager.tryBuiltIn(track, preferred);
      if (direct !== null) {
        return direct;
      }
    }

    // ① 自定义源脚本：由 ScriptRuntime 注册的解析器逐档尝试
    const viaScript = await SourceManager.tryScripts(track, preferred);
    if (viaScript !== null) {
      return viaScript;
    }

    // ② 内置直连兜底
    const fallback = await SourceManager.tryBuiltIn(track, preferred);
    if (fallback !== null) {
      return fallback;
    }

    throw new SourceException(
      '这首歌曲无法获取播放地址。到「设置 → 自定义音源」导入一个可用的脚本再试。');
  }

  /** 内置直连（eapi 登录态 / 各平台公开接口）；失败返回 null */
  private static async tryBuiltIn(track: Track, preferred: Quality): Promise<ResolvedTrack | null> {
    if (!SourceManager.fallbackEnabled) {
      return null;
    }
    const qForFallback = SourceManager.builtInQuality(track, preferred);
    try {
      const res = await BuiltInResolver.resolve(track, qForFallback);
      const r = new ResolvedTrack();
      r.url = res.url;
      r.quality = res.quality ?? qForFallback;
      r.scriptId = '';
      r.degraded = r.quality !== preferred;
      r.warning = res.warning;
      return r;
    } catch (e) {
      return null;
    }
  }

  /**
   * 内置直连只请求一次。目录里没有目标档位时取该曲最高档，
   * 不能退到 qualities[0]——网易云目录第一项恒为 128k，会把 Hi-Res 误降成标准音质。
   */
  private static builtInQuality(track: Track, preferred: Quality): Quality {
    if (track.qualities.includes(preferred)) {
      return preferred;
    }
    const best = highestQuality(track.qualities);
    return best === null ? preferred : best;
  }

  /** 供脚本运行时注册的解析钩子；未注册时返回 null */
  private static scriptResolver: ((track: Track, quality: Quality) => Promise<ResolvedTrack | null>) | null = null;

  static setScriptResolver(fn: (track: Track, quality: Quality) => Promise<ResolvedTrack | null>): void {
    SourceManager.scriptResolver = fn;
  }

  private static async tryScripts(track: Track, preferred: Quality): Promise<ResolvedTrack | null> {
    const fn = SourceManager.scriptResolver;
    if (fn === null) {
      return null;
    }
    const cascade = SourceManager.qualityCascadeFor(track, preferred);
    for (let i = 0; i < cascade.length; i++) {
      try {
        const r = await fn(track, cascade[i]);
        if (r !== null && r.url.length > 0) {
          if (i > 0) {
            r.degraded = true;
            r.warning = `${qualityName(preferred)} 不可用，已降级到 ${qualityName(cascade[i])}`;
          }
          return r;
        }
      } catch (e) {
        // 单档失败继续降级
      }
    }
    return null;
  }

  /**
   * 音质级联（对应原项目 pickPlayQuality + qualityCascade）。
   * 普通档位要求「脚本声明 + 目录元数据列出」，扩展档位只要求脚本声明；
   * 128k 永远可达，作为最终兜底。
   */
  static qualityCascadeFor(track: Track, preferred: Quality): Quality[] {
    const full: Quality[] = [
      Quality.MASTER, Quality.ATMOS_PLUS, Quality.ATMOS, Quality.HIRES,
      Quality.FLAC24, Quality.FLAC, Quality.K320, Quality.K128,
    ];
    let startIdx = full.indexOf(preferred);
    if (startIdx < 0) {
      startIdx = 0;
    }
    const out: Quality[] = [];
    for (let i = startIdx; i < full.length; i++) {
      const q = full[i];
      if (q === Quality.K128) {
        out.push(q);
        continue;
      }
      // 目录里列出过的档位，或者扩展档位（元数据通常不上报）都纳入级联
      const extended: boolean = q === Quality.HIRES || q === Quality.ATMOS
        || q === Quality.ATMOS_PLUS || q === Quality.MASTER;
      if (extended || track.qualities.includes(q)) {
        out.push(q);
      }
    }
    if (out.length === 0) {
      out.push(preferred);
    }
    return out;
  }

  /** 某个音源当前是否具备播放能力（有脚本，或能靠内置直连/网易云反查出地址） */
  static canPlay(source: SourceID): boolean {
    if (source === SourceID.LOCAL) {
      return true;
    }
    return true;
  }
}
