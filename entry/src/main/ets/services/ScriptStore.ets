import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { UserScript, UserScriptJson, userScriptFromJson } from '../model/Script';

/** 持久化数据：一个激活脚本 id + 全部已导入脚本列表 */
export interface ScriptStoreData {
  activeId: string;
  scripts: UserScript[];
}

interface ScriptStoreJson {
  activeId?: string;
  scripts?: UserScriptJson[];
}

/**
 * 自定义源脚本的本地持久化（对应原项目 data/store/ScriptStore.kt + JsonStore）。
 * 存到应用 filesDir/scripts.json，结构 { activeId, scripts: [...] }。
 * 单激活模型：同一时刻只有 activeId 指向的脚本会被装进运行时。
 */
export class ScriptStore {
  private static filePath(ctx: common.UIAbilityContext): string {
    return `${ctx.filesDir}/scripts.json`;
  }

  /** 读取全部脚本；文件不存在或损坏时返回空数据 */
  static load(ctx: common.UIAbilityContext): ScriptStoreData {
    const data: ScriptStoreData = { activeId: '', scripts: [] };
    let text = '';
    try {
      const f = fileIo.openSync(ScriptStore.filePath(ctx), fileIo.OpenMode.READ_ONLY);
      try {
        const stat = fileIo.statSync(f.fd);
        if (stat.size > 0) {
          const buf = new ArrayBuffer(stat.size);
          fileIo.readSync(f.fd, buf);
          text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
        }
      } finally {
        fileIo.closeSync(f);
      }
    } catch (e) {
      // 首次运行无文件，忽略
      return data;
    }
    if (text.length === 0) {
      return data;
    }
    try {
      const j = JSON.parse(text) as ScriptStoreJson;
      data.activeId = j.activeId ?? '';
      const arr = j.scripts ?? [];
      for (const s of arr) {
        data.scripts.push(userScriptFromJson(s));
      }
    } catch (e) {
      // JSON 损坏，丢弃旧数据，避免启动崩溃
    }
    return data;
  }

  /** 覆盖写回 */
  static save(ctx: common.UIAbilityContext, data: ScriptStoreData): void {
    const json: ScriptStoreJson = {
      activeId: data.activeId,
      scripts: data.scripts.map((s: UserScript): UserScriptJson => ({
        id: s.id,
        name: s.name,
        description: s.description,
        version: s.version,
        author: s.author,
        homepage: s.homepage,
        rawScript: s.rawScript,
        importedAt: s.importedAt,
        enabled: s.enabled,
        sourceUrl: s.sourceUrl,
      })),
    };
    const text = JSON.stringify(json);
    const f = fileIo.openSync(ScriptStore.filePath(ctx),
      fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(f.fd, text);
    } finally {
      fileIo.closeSync(f);
    }
  }
}
