import { Track } from '../model/Core';
import { BuiltInLyricResolver, RawLyric } from '../source/BuiltInLyricResolver';

/**
 * 歌词获取：自定义源脚本 → 内置直连接口。
 * 脚本运行时接入后，会先尝试脚本返回的 lyric/tlyric。
 */
export class LyricsFetcher {
  /** 脚本歌词钩子，由脚本运行时注册 */
  private static scriptLyric: ((track: Track) => Promise<RawLyric | null>) | null = null;

  private static cache: Map<string, RawLyric> = new Map<string, RawLyric>();

  static setScriptResolver(fn: (track: Track) => Promise<RawLyric | null>): void {
    LyricsFetcher.scriptLyric = fn;
  }

  static async fetch(track: Track): Promise<RawLyric> {
    const cached = LyricsFetcher.cache.get(track.id);
    if (cached !== undefined) {
      return cached;
    }
    // ① 脚本
    if (LyricsFetcher.scriptLyric !== null) {
      try {
        const r = await LyricsFetcher.scriptLyric(track);
        if (r !== null && r.lyric.length > 0) {
          LyricsFetcher.cache.set(track.id, r);
          return r;
        }
      } catch (e) {
        // 落到直连
      }
    }
    // ② 直连
    try {
      const r = await BuiltInLyricResolver.fetch(track);
      if (r !== null && r.lyric.length > 0) {
        LyricsFetcher.cache.set(track.id, r);
        return r;
      }
    } catch (e) {
      // 返回空歌词
    }
    return new RawLyric();
  }

  static clear(): void {
    LyricsFetcher.cache.clear();
  }
}
