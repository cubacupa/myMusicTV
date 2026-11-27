import { http } from '@kit.NetworkKit';

export const MOBILE_UA: string =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

/** 平台目录接口失败 */
export class CatalogException extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'CatalogException';
  }
}

/** 带响应头的原始响应 */
export class HttpRawResponse {
  text: string = '';
  setCookies: string[] = [];
}

/** 目录 / 搜索 / 榜单 / 歌单的直连 HTTP 封装，对应原项目 CatalogHttp */
export class Http {
  static async getText(url: string, headers?: Record<string, string>): Promise<string> {
    return Http.request(url, http.RequestMethod.GET, null, headers ?? {}, '');
  }

  static async postForm(url: string, form: string, headers?: Record<string, string>): Promise<string> {
    return Http.request(url, http.RequestMethod.POST, form, headers ?? {},
      'application/x-www-form-urlencoded');
  }

  static async postJson(url: string, body: string, headers?: Record<string, string>): Promise<string> {
    return Http.request(url, http.RequestMethod.POST, body, headers ?? {}, 'application/json');
  }

  /** 需要读取响应头（如登录下发的 Set-Cookie）时用 */
  static async postFormRaw(url: string, form: string, headers?: Record<string, string>): Promise<HttpRawResponse> {
    const req = http.createHttp();
    try {
      const h: Record<string, string> = {};
      const hs: Record<string, string> = headers ?? {};
      for (const k of Object.keys(hs)) {
        h[k] = hs[k];
      }
      h['Content-Type'] = 'application/x-www-form-urlencoded';
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: h,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 20000,
        usingCache: false,
      };
      opts.extraData = form;
      const resp = await req.request(url, opts);
      const out = new HttpRawResponse();
      const result = resp.result;
      out.text = typeof result === 'string' ? result as string : JSON.stringify(result);
      const raw = resp.header as Record<string, Object>;
      for (const k of Object.keys(raw)) {
        if (k.toLowerCase() !== 'set-cookie') {
          continue;
        }
        const v = raw[k];
        if (typeof v === 'string') {
          out.setCookies.push(v as string);
        } else if (Array.isArray(v)) {
          for (const item of v as string[]) {
            out.setCookies.push(item);
          }
        }
      }
      return out;
    } finally {
      req.destroy();
    }
  }

  private static async request(url: string, method: http.RequestMethod, body: string | null,
    headers: Record<string, string>, contentType: string): Promise<string> {
    const req = http.createHttp();
    try {
      const h: Record<string, string> = {};
      let hasUa = false;
      for (const k of Object.keys(headers)) {
        h[k] = headers[k];
        if (k.toLowerCase() === 'user-agent') {
          hasUa = true;
        }
      }
      if (!hasUa) {
        h['User-Agent'] = MOBILE_UA;
      }
      if (contentType.length > 0) {
        h['Content-Type'] = contentType;
      }
      const opts: http.HttpRequestOptions = {
        method: method,
        header: h,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 12000,
        readTimeout: 20000,
        usingCache: false,
      };
      if (body !== null) {
        opts.extraData = body;
      }
      const resp = await req.request(url, opts);
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new CatalogException(`HTTP ${resp.responseCode}`);
      }
      const result = resp.result;
      if (typeof result === 'string') {
        return result as string;
      }
      return JSON.stringify(result);
    } finally {
      req.destroy();
    }
  }
}

/** URL 参数编码：与原项目一致，空格编码成 %20 而不是 + */
export function urlEncode(s: string): string {
  return encodeURIComponent(s);
}
