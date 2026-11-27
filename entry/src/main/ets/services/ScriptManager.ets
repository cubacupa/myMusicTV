import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { http } from '@kit.NetworkKit';
import { Quality, ResolvedTrack, Track } from '../model/Core';
import { RawLyric } from '../source/BuiltInLyricResolver';
import { UserScript, parseScriptHeader } from '../model/Script';
import { ScriptStore, ScriptStoreData } from './ScriptStore';
import { LxRuntime } from './LxRuntime';
import { SourceManager } from '../source/SourceManager';
import { LyricsFetcher } from '../playback/LyricsFetcher';

const DOMAIN: number = 0x0003;
const TAG: string = 'ScriptMgr';

export interface ImportResult {
  ok: boolean;
  name: string;
  error: string;
}

/**
 * 自定义源脚本的编排层：
 *  - 启动时把激活脚本装进 LxRuntime，并注册为 SourceManager / LyricsFetcher 的脚本解析器
 *  - 导入 / 激活 / 删除脚本（持久化到 ScriptStore）
 * 单激活模型：同一时刻只运行一个脚本。
 */
export class ScriptManager {
  private static booted: boolean = false;

  /** 启动时调用：需先完成 LxRuntime.init + selfTest。失败不影响内置直连兜底。 */
  static async boot(ctx: common.UIAbilityContext): Promise<void> {
    if (ScriptManager.booted) {
      return;
    }
    ScriptManager.booted = true;
    ScriptManager.registerResolvers();
    const data = ScriptStore.load(ctx);
    const active = ScriptManager.findById(data, data.activeId);
    if (active === null) {
      hilog.info(DOMAIN, TAG, 'no active script on boot');
      return;
    }
    LxRuntime.resetEngine();
    const err = LxRuntime.loadScript(active.rawScript, active.name);
    if (err.length > 0) {
      hilog.error(DOMAIN, TAG, 'active script load failed: %{public}s', err);
    } else {
      hilog.info(DOMAIN, TAG, 'active script loaded: %{public}s', active.name);
    }
  }

  private static registerResolvers(): void {
    SourceManager.setScriptResolver((track: Track, quality: Quality): Promise<ResolvedTrack | null> => {
      return LxRuntime.resolveTrack(track, quality);
    });
    LyricsFetcher.setScriptResolver((track: Track): Promise<RawLyric | null> => {
      return LxRuntime.resolveLyric(track);
    });
  }

  static list(ctx: common.UIAbilityContext): ScriptStoreData {
    return ScriptStore.load(ctx);
  }

  static activeName(): string {
    return LxRuntime.hasScript() ? LxRuntime.activeName() : '';
  }

  /**
   * 导入一个脚本并设为激活。先验证能成功加载，再持久化。
   * 同名 + 同作者视为更新覆盖。
   */
  static async importAndActivate(ctx: common.UIAbilityContext, raw: string, sourceUrl: string = ''): Promise<ImportResult> {
    const trimmed = raw.trim();
    if (trimmed.length < 20) {
      return { ok: false, name: '', error: '脚本内容过短，疑似粘贴不完整' };
    }
    const header = parseScriptHeader(trimmed, '未命名脚本');
    if (header.name.length === 0) {
      return { ok: false, name: '', error: '脚本头部缺少 @name 标记' };
    }

    // 先验证引擎能跑通（reset 后载入，避免和旧脚本互相污染）
    LxRuntime.resetEngine();
    const err = LxRuntime.loadScript(trimmed, header.name);
    if (err.length > 0) {
      // 加载失败：恢复到之前的激活脚本，避免把可用脚本也清掉
      ScriptManager.reloadActive(ctx);
      return { ok: false, name: header.name, error: err };
    }

    // 持久化
    const data = ScriptStore.load(ctx);
    const existing = data.scripts.find((s: UserScript) => s.name === header.name && s.author === header.author);
    let script: UserScript;
    if (existing !== undefined) {
      script = existing;
      script.rawScript = trimmed;
      script.description = header.description;
      script.version = header.version;
      script.homepage = header.homepage;
      script.importedAt = Date.now();
      script.enabled = true;
      if (sourceUrl.length > 0) {
        script.sourceUrl = sourceUrl;
      }
    } else {
      script = new UserScript(UserScript.newId(), header.name, trimmed);
      script.description = header.description;
      script.version = header.version;
      script.author = header.author;
      script.homepage = header.homepage;
      script.sourceUrl = sourceUrl;
      data.scripts.push(script);
    }
    data.activeId = script.id;
    ScriptStore.save(ctx, data);
    hilog.info(DOMAIN, TAG, 'script imported & active: %{public}s', script.name);
    return { ok: true, name: script.name, error: '' };
  }

  /**
   * 从链接导入：下载脚本文本后走 importAndActivate。
   * 电视上直接粘贴 20KB 源码不现实，链接导入（配合内置音源库）才是可用入口。
   */
  static async importFromUrl(ctx: common.UIAbilityContext, url: string): Promise<ImportResult> {
    const u = url.trim();
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      return { ok: false, name: '', error: '链接需以 http:// 或 https:// 开头' };
    }
    let raw = '';
    try {
      raw = await ScriptManager.fetchText(u);
    } catch (e) {
      const ex = e as Error;
      return { ok: false, name: '', error: `下载失败：${ex.message}` };
    }
    if (raw.length < 20) {
      return { ok: false, name: '', error: '下载内容为空，链接可能已失效' };
    }
    if (raw.length > 4 * 1024 * 1024) {
      return { ok: false, name: '', error: '脚本体积异常（>4MB），已拒绝' };
    }
    hilog.info(DOMAIN, TAG, 'script downloaded %{public}d bytes from %{public}s', raw.length, u);
    return ScriptManager.importAndActivate(ctx, raw, u);
  }

  private static async fetchText(url: string): Promise<string> {
    const req = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 30000,
        usingCache: false,
      };
      const resp = await req.request(url, options);
      if (resp.responseCode >= 400) {
        throw new Error(`HTTP ${resp.responseCode}`);
      }
      return typeof resp.result === 'string' ? resp.result as string : '';
    } finally {
      req.destroy();
    }
  }

  static activate(ctx: common.UIAbilityContext, id: string): void {
    const data = ScriptStore.load(ctx);
    const script = ScriptManager.findById(data, id);
    if (script === null) {
      return;
    }
    LxRuntime.resetEngine();
    const err = LxRuntime.loadScript(script.rawScript, script.name);
    if (err.length > 0) {
      hilog.error(DOMAIN, TAG, 'activate failed: %{public}s', err);
      return;
    }
    data.activeId = id;
    ScriptStore.save(ctx, data);
    hilog.info(DOMAIN, TAG, 'activated: %{public}s', script.name);
  }

  static remove(ctx: common.UIAbilityContext, id: string): void {
    const data = ScriptStore.load(ctx);
    data.scripts = data.scripts.filter((s: UserScript) => s.id !== id);
    if (data.activeId === id) {
      data.activeId = '';
      LxRuntime.resetEngine();
    }
    ScriptStore.save(ctx, data);
  }

  /** 重新载入当前激活脚本（用于导入失败后的回滚） */
  private static reloadActive(ctx: common.UIAbilityContext): void {
    const data = ScriptStore.load(ctx);
    const active = ScriptManager.findById(data, data.activeId);
    if (active === null) {
      LxRuntime.resetEngine();
      return;
    }
    LxRuntime.resetEngine();
    LxRuntime.loadScript(active.rawScript, active.name);
  }

  private static findById(data: ScriptStoreData, id: string): UserScript | null {
    if (id.length === 0) {
      return null;
    }
    for (const s of data.scripts) {
      if (s.id === id) {
        return s;
      }
    }
    return null;
  }
}
