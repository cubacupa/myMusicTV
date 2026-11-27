/**
 * 动态 JSON 取值工具。
 * 平台接口结构多变且嵌套深，逐层定义 interface 成本过高，
 * 这里统一用 Record 索引访问 + 类型守卫，避免 any 与频繁断言。
 */

export function asObject(v: Object | null | undefined): Record<string, Object> | null {
  if (v === null || v === undefined) {
    return null;
  }
  if (v instanceof Object) {
    return v as Record<string, Object>;
  }
  return null;
}

export function asArray(v: Object | null | undefined): Object[] {
  if (v instanceof Array) {
    return v as Object[];
  }
  return [];
}

export function asStr(v: Object | null | undefined, fallback: string = ''): string {
  if (v === null || v === undefined) {
    return fallback;
  }
  if (typeof v === 'string') {
    return v as string;
  }
  if (typeof v === 'number') {
    return (v as number).toString();
  }
  if (typeof v === 'boolean') {
    return (v as boolean) ? 'true' : 'false';
  }
  return fallback;
}

export function asNum(v: Object | null | undefined, fallback: number = 0): number {
  if (v === null || v === undefined) {
    return fallback;
  }
  if (typeof v === 'number') {
    return v as number;
  }
  if (typeof v === 'string') {
    const n = Number(v as string);
    return Number.isNaN(n) ? fallback : n;
  }
  return fallback;
}

export function asBool(v: Object | null | undefined): boolean {
  if (v === null || v === undefined) {
    return false;
  }
  if (typeof v === 'boolean') {
    return v as boolean;
  }
  if (typeof v === 'number') {
    return (v as number) !== 0;
  }
  if (typeof v === 'string') {
    return (v as string).length > 0;
  }
  return false;
}

/** 取嵌套字段：get(obj, 'data', 'body', 'list') */
export function pick(v: Object | null | undefined, path: string[]): Object | null {
  let cur: Object | null = v ?? null;
  for (const key of path) {
    const obj = asObject(cur);
    if (obj === null) {
      return null;
    }
    const next = obj[key];
    if (next === undefined || next === null) {
      return null;
    }
    cur = next;
  }
  return cur;
}

export function parseJson(text: string): Record<string, Object> | null {
  try {
    const v = JSON.parse(text) as Object;
    return asObject(v);
  } catch (e) {
    return null;
  }
}

export function parseJsonArray(text: string): Object[] {
  try {
    const v = JSON.parse(text) as Object;
    return asArray(v);
  } catch (e) {
    return [];
  }
}

/** 播放量格式化：亿 / 万 / 原值 */
export function formatPlayCount(n: number): string {
  if (n > 100000000) {
    return `${(n / 100000000).toFixed(1)}亿`;
  }
  if (n > 10000) {
    return `${(n / 10000).toFixed(1)}万`;
  }
  return `${n}`;
}

const NAMED_ENTITIES: Record<string, string> = {
  '&amp;': '&',
  '&lt;': '<',
  '&gt;': '>',
  '&quot;': '"',
  '&apos;': '\'',
  '&nbsp;': ' ',
  '&middot;': '·',
  '&ndash;': '–',
  '&mdash;': '—',
  '&hellip;': '…',
};

/** 解码平台标题里的 HTML 实体 */
export function decodeHtmlEntities(s: string): string {
  if (s.indexOf('&') < 0) {
    return s;
  }
  let out = s;
  for (const k of Object.keys(NAMED_ENTITIES)) {
    out = out.split(k).join(NAMED_ENTITIES[k]);
  }
  out = out.replace(/&#(\d+);/g, (m: string, d: string) => {
    const code = Number(d);
    return Number.isNaN(code) ? m : String.fromCharCode(code);
  });
  out = out.replace(/&#[xX]([0-9A-Fa-f]+);/g, (m: string, h: string) => {
    const code = Number.parseInt(h, 16);
    return Number.isNaN(code) ? m : String.fromCharCode(code);
  });
  return out;
}

/**
 * 酷我 search.kuwo.cn/r.s 返回的类 JS 对象文本（键名不带引号），
 * 需要先把裸标识符键补上引号再解析。
 */
export class KuwoTolerantJSON {
  static array(text: string, key: string): Object[] {
    const direct = parseJson(text);
    if (direct !== null) {
      const arr = asArray(direct[key]);
      if (arr.length > 0 || direct[key] instanceof Array) {
        return arr;
      }
    }
    const keyMarker = `${key}:`;
    const markerIdx = text.indexOf(keyMarker);
    if (markerIdx < 0) {
      return [];
    }
    const after = text.substring(markerIdx + keyMarker.length);
    const start = after.indexOf('[');
    if (start < 0) {
      return [];
    }
    let depth = 0;
    let endIdx = -1;
    for (let i = start; i < after.length; i++) {
      const ch = after.charAt(i);
      if (ch === '[') {
        depth++;
      } else if (ch === ']') {
        depth--;
        if (depth === 0) {
          endIdx = i;
          break;
        }
      }
    }
    if (endIdx < 0) {
      return [];
    }
    const body = after.substring(start, endIdx + 1)
      .replace(/([{,\s])([A-Za-z_][A-Za-z0-9_]*)\s*:/g, '$1"$2":');
    return parseJsonArray(body);
  }
}
