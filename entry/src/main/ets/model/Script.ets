import { Quality, SourceID } from './Core';

/** 一个已导入的 lx-music v4 自定义源脚本 */
export class UserScript {
  id: string = '';
  name: string = '';
  description: string = '';
  version: string = '';
  author: string = '';
  homepage: string = '';
  rawScript: string = '';
  importedAt: number = 0;
  enabled: boolean = true;
  /** 从内置音源库安装时记录的下载链接；用于把库条目和已装脚本一一对上 */
  sourceUrl: string = '';

  constructor(id: string = '', name: string = '', rawScript: string = '') {
    this.id = id;
    this.name = name;
    this.rawScript = rawScript;
    this.importedAt = Date.now();
  }

  static newId(): string {
    return `sc_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
  }
}

/** 脚本通过 lx.send('inited', { sources }) 上报的能力 */
export class SourceCapability {
  type: string = 'music';
  actions: string[] = [];
  qualities: Quality[] = [];
}

export class ScriptCapabilities {
  sources: Map<string, SourceCapability> = new Map<string, SourceCapability>();
}

export interface UserScriptJson {
  id?: string;
  name?: string;
  description?: string;
  version?: string;
  author?: string;
  homepage?: string;
  rawScript?: string;
  importedAt?: number;
  enabled?: boolean;
  sourceUrl?: string;
}

export function userScriptFromJson(j: UserScriptJson): UserScript {
  const s = new UserScript(j.id ?? UserScript.newId(), j.name ?? '', j.rawScript ?? '');
  s.description = j.description ?? '';
  s.version = j.version ?? '';
  s.author = j.author ?? '';
  s.homepage = j.homepage ?? '';
  s.importedAt = j.importedAt ?? 0;
  s.enabled = j.enabled ?? true;
  s.sourceUrl = j.sourceUrl ?? '';
  return s;
}

/** 脚本能力表里按音源 key 取可用音质 */
export function capabilityQualities(caps: ScriptCapabilities, source: SourceID): Quality[] {
  const cap = caps.sources.get(source as string);
  if (!cap) {
    return [];
  }
  return cap.qualities;
}

/** 脚本头部注释里解析出的元信息（@name / @version / @author 等） */
export class ScriptHeader {
  name: string = '';
  description: string = '';
  version: string = '';
  author: string = '';
  homepage: string = '';
}

/**
 * 解析脚本首部注释里的 @name/@description/@version/@author/@homepage。
 * 只扫前 2000 字符，避免大脚本全文正则。fallbackName 用于缺省时给个可读名字。
 */
export function parseScriptHeader(raw: string, fallbackName: string): ScriptHeader {
  const out = new ScriptHeader();
  out.name = fallbackName;
  const head = raw.substring(0, 2000);
  const fields: string[] = ['name', 'description', 'version', 'author', 'homepage'];
  for (const f of fields) {
    const re = new RegExp(`@${f}\\s+([^\\n\\r*]+)`);
    const m = head.match(re);
    if (m !== null && m.length > 1) {
      const v = m[1].trim();
      if (f === 'name') {
        out.name = v;
      } else if (f === 'description') {
        out.description = v;
      } else if (f === 'version') {
        out.version = v;
      } else if (f === 'author') {
        out.author = v;
      } else if (f === 'homepage') {
        out.homepage = v;
      }
    }
  }
  return out;
}
