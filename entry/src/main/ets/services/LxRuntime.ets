import { common } from '@kit.AbilityKit';
import { util, buffer } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { probe, runScript, emit } from 'libentry.so';
import { MOBILE_UA } from '../common/Http';
import { Quality, QUALITY_ORDER, ResolvedTrack, Track } from '../model/Core';
import { RawLyric } from '../source/BuiltInLyricResolver';
import { parseScriptHeader } from '../model/Script';

const DOMAIN: number = 0x0002;
const TAG: string = 'LxRuntime';

/** 脚本调用 request 事件时传入的音乐信息（自检用最小集；真实播放由 buildMusicInfo 构造完整 v4 musicInfo） */
export interface LxMusicInfo {
  songmid: string;
  name: string;
  singer: string;
  albumName?: string;
  interval?: string;
  img?: string;
}

class LxRequestDone {
  ok: boolean = false;
  data: string = '';
  err: string = '';
}

class LxHttpOptions {
  method: string = 'GET';
  headers: Record<string, string> = {};
  /** 官方 lx.request 允许 body 传字符串或对象（对象按 JSON 发送） */
  body: Object = '';
  form: Record<string, string> = {};
  timeout: number = 15000;
}

class LxHttpPayload {
  url: string = '';
  options: LxHttpOptions = new LxHttpOptions();
}

class AesPayload {
  m: string = '';
  d: string = '';
  k: string = '';
  iv: string = '';
}

class RsaPayload {
  d: string = '';
  k: string = '';
}

function b64Decode(s: string): Uint8Array {
  return new Uint8Array(buffer.from(s, 'base64').buffer);
}

function utf8Bytes(s: string): Uint8Array {
  return new Uint8Array(buffer.from(s, 'utf8').buffer);
}

function b64Encode(data: Uint8Array): string {
  return buffer.from(data).toString('base64');
}

/**
 * lx-music 自定义源运行时。
 * JS 引擎是内嵌的 QuickJS（原生模块 libentry.so），不依赖系统 JSVM，
 * 因此不受 HarmonyOS 的 ACL 权限限制。
 *
 * 单激活模型：全局只有一个 QuickJS 上下文，同一时刻只装一个脚本；
 * 切换脚本前先 resetEngine 重跑契约层清空旧 handler。
 */
export class LxRuntime {
  private static booted: boolean = false;
  private static ctx: common.UIAbilityContext | null = null;
  private static pending: Map<string, (r: LxRequestDone) => void> = new Map();
  private static seq: number = 0;
  private static lastError: string = '';
  private static sourceJson: string = '';
  private static bootstrapSrc: string = '';
  private static scriptLoaded: boolean = false;
  private static activeScriptName: string = '';

  /** 初始化引擎并注入契约层，只需调用一次 */
  static async init(ctx: common.UIAbilityContext): Promise<void> {
    if (LxRuntime.booted) {
      return;
    }
    LxRuntime.ctx = ctx;
    try {
      const boot = LxRuntime.readRaw('lx_bootstrap.js');
      if (boot.length === 0) {
        LxRuntime.lastError = 'bootstrap 读取失败';
        return;
      }
      LxRuntime.bootstrapSrc = boot;
      const err = runScript(LxRuntime.host, boot);
      if (err.length > 0) {
        LxRuntime.lastError = `bootstrap 失败: ${err}`;
        hilog.error(DOMAIN, TAG, '%{public}s', LxRuntime.lastError);
        return;
      }
      LxRuntime.booted = true;
      hilog.info(DOMAIN, TAG, 'bootstrap loaded');
    } catch (e) {
      const ex = e as Error;
      LxRuntime.lastError = `引擎初始化失败: ${ex.message}`;
      hilog.error(DOMAIN, TAG, '%{public}s', LxRuntime.lastError);
    }
  }

  static isReady(): boolean {
    return LxRuntime.booted;
  }

  static error(): string {
    return LxRuntime.lastError;
  }

  /** 当前已加载脚本支持的源信息（JSON） */
  static sourcesJson(): string {
    return LxRuntime.sourceJson;
  }

  /** 是否已成功装入一个可用脚本 */
  static hasScript(): boolean {
    return LxRuntime.scriptLoaded;
  }

  static activeName(): string {
    return LxRuntime.activeScriptName;
  }

  /** 重跑契约层，清空旧脚本注册的 request handler 与上报的源信息 */
  static resetEngine(): void {
    LxRuntime.scriptLoaded = false;
    LxRuntime.activeScriptName = '';
    LxRuntime.sourceJson = '';
    if (!LxRuntime.booted || LxRuntime.bootstrapSrc.length === 0) {
      return;
    }
    const err = runScript(LxRuntime.host, LxRuntime.bootstrapSrc);
    if (err.length > 0) {
      hilog.error(DOMAIN, TAG, 'reset bootstrap failed: %{public}s', err);
    }
  }

  /** 装载用户脚本，返回 "" 表示成功 */
  static loadScript(source: string, name: string): string {
    if (!LxRuntime.booted) {
      LxRuntime.scriptLoaded = false;
      return LxRuntime.lastError.length > 0 ? LxRuntime.lastError : '引擎未初始化';
    }
    const header = parseScriptHeader(source, name);
    const inject = `globalThis.__lx_script_info__ = ${JSON.stringify(header)};`;
    const injectErr = runScript(LxRuntime.host, inject);
    if (injectErr.length > 0) {
      LxRuntime.scriptLoaded = false;
      return `脚本信息注入失败: ${injectErr}`;
    }
    LxRuntime.sourceJson = '';
    const err = runScript(LxRuntime.host, source);
    if (err.length > 0) {
      LxRuntime.scriptLoaded = false;
      return err;
    }
    if (LxRuntime.sourceJson.length === 0) {
      LxRuntime.scriptLoaded = false;
      return '脚本没有上报任何音源（未调用 send(inited)）';
    }
    LxRuntime.scriptLoaded = true;
    LxRuntime.activeScriptName = header.name;
    return '';
  }

  /** 请求某个源的播放地址（自检用）。musicInfoJson 是已序列化的 musicInfo JSON。 */
  static async musicUrl(source: string, musicInfoJson: string, quality: string): Promise<string> {
    return LxRuntime.requestAction('musicUrl', source, musicInfoJson, quality);
  }

  /** 通用脚本请求：action ∈ {musicUrl, lyric}，返回脚本回传的原始 data 字符串 */
  private static async requestAction(action: string, source: string, musicInfoJson: string,
    type: string): Promise<string> {
    if (!LxRuntime.booted) {
      throw new Error('脚本引擎未初始化');
    }
    const seq = String(++LxRuntime.seq);
    const payloadJson =
      `{"action":${JSON.stringify(action)},"info":{"type":${JSON.stringify(type)},"musicInfo":${musicInfoJson}}}`;

    const result = await new Promise<LxRequestDone>((resolve: (r: LxRequestDone) => void,
      reject: (e: Error) => void) => {
      // 脚本回调内部异常时 Promise 可能永不 settle，这里加超时兜底，避免播放链路卡死
      const timer = setTimeout(() => {
        if (LxRuntime.pending.has(seq)) {
          LxRuntime.pending.delete(seq);
          reject(new Error('脚本解析超时'));
        }
      }, 20000);
      LxRuntime.pending.set(seq, (r: LxRequestDone) => {
        clearTimeout(timer);
        resolve(r);
      });
      let ret: string = '';
      try {
        ret = emit('request', seq, source, payloadJson);
      } catch (e) {
        clearTimeout(timer);
        LxRuntime.pending.delete(seq);
        const ex = e as Error;
        reject(new Error(ex.message));
        return;
      }
      if (ret.length > 0) {
        clearTimeout(timer);
        LxRuntime.pending.delete(seq);
        reject(new Error(ret));
      }
    });

    if (!result.ok) {
      throw new Error(result.err.length > 0 ? result.err : '脚本没有返回结果');
    }
    return result.data;
  }

  /**
   * 播放链路入口：用当前激活脚本解析某首歌的播放地址。
   * 失败 / 无脚本返回 null，由 SourceManager 降级到内置直连。
   */
  static async resolveTrack(track: Track, quality: Quality): Promise<ResolvedTrack | null> {
    if (!LxRuntime.scriptLoaded) {
      return null;
    }
    const infoJson = LxRuntime.buildMusicInfoJson(track);
    let raw: string;
    try {
      raw = await LxRuntime.requestAction('musicUrl', track.source, infoJson, quality);
    } catch (e) {
      return null;
    }
    const url = LxRuntime.parseMusicUrl(raw);
    if (url === null) {
      return null;
    }
    const r = new ResolvedTrack();
    r.url = url;
    r.quality = quality;
    r.scriptId = LxRuntime.activeScriptName;
    return r;
  }

  /**
   * 构造 v4 协议 musicInfo 的 JSON 字符串（对应原项目 SourceManager.makeOldMusicInfo）。
   * 直接拼字符串而非构造对象，是因为 ArkTS 严格模式禁止索引签名与动态属性访问，
   * 而 musicInfo 需要透传 track.extras 里的平台专有字段（hash / strMediaMid / mvId 等）。
   * 每个值都用 JSON.stringify 转义，保证歌名含引号时仍合法。
   */
  private static buildMusicInfoJson(track: Track): string {
    const types: Quality[] = QUALITY_ORDER.filter((q: Quality) => track.qualities.includes(q));

    const typeParts: string[] = [];
    const mapParts: string[] = [];
    for (const q of types) {
      const qk = JSON.stringify(q);
      typeParts.push(`{"type":${qk},"size":""}`);
      mapParts.push(`${qk}:{"size":""}`);
    }
    const typesJson = `[${typeParts.join(',')}]`;
    const mapJson = `{${mapParts.join(',')}}`;

    const fields: string[] = [
      `"songmid":${JSON.stringify(track.songmid)}`,
      `"name":${JSON.stringify(track.name)}`,
      `"singer":${JSON.stringify(track.singer)}`,
      `"source":${JSON.stringify(track.source)}`,
      `"albumName":${JSON.stringify(track.albumName ?? '')}`,
      `"albumId":${JSON.stringify(track.albumId ?? '')}`,
      `"interval":${JSON.stringify(track.intervalText)}`,
      `"img":${JSON.stringify(track.picURL ?? '')}`,
      `"types":${typesJson}`,
      `"_types":${mapJson}`,
      `"typeUrl":{}`,
    ];
    const keys = Object.keys(track.extras);
    for (const k of keys) {
      fields.push(`${JSON.stringify(k)}:${JSON.stringify(track.extras[k])}`);
    }
    return `{${fields.join(',')}}`;
  }

  /** 解析脚本 musicUrl 返回值：兼容纯 URL 字符串 / {url} / {data:{url}} */
  private static parseMusicUrl(raw: string): string | null {
    if (raw === null || raw === undefined) {
      return null;
    }
    const s = raw.trim();
    if (s.length === 0) {
      return null;
    }
    if (s.startsWith('http')) {
      return s;
    }
    if (s.startsWith('{') || s.startsWith('[')) {
      try {
        const obj = JSON.parse(s) as Record<string, Object>;
        if (obj && typeof obj === 'object') {
          const top = obj['url'];
          if (typeof top === 'string' && (top as string).startsWith('http')) {
            return top as string;
          }
          const data = obj['data'];
          if (data && typeof data === 'object') {
            const inner = (data as Record<string, Object>)['url'];
            if (typeof inner === 'string' && (inner as string).startsWith('http')) {
              return inner as string;
            }
          }
        }
      } catch (e) {
        // 不是合法 JSON，落到下方返回 null
      }
    }
    return null;
  }

  /** 脚本歌词解析（lyric 动作），失败返回 null 由 LyricsFetcher 走直连兜底 */
  static async resolveLyric(track: Track): Promise<RawLyric | null> {
    if (!LxRuntime.scriptLoaded) {
      return null;
    }
    const infoJson = LxRuntime.buildMusicInfoJson(track);
    let raw: string;
    try {
      raw = await LxRuntime.requestAction('lyric', track.source, infoJson, '');
    } catch (e) {
      return null;
    }
    if (raw === null || raw === undefined) {
      return null;
    }
    const s = raw.trim();
    if (s.length === 0) {
      return null;
    }
    if (s.startsWith('{')) {
      try {
        const obj = JSON.parse(s) as Record<string, Object>;
        const lyric = typeof obj['lyric'] === 'string' ? (obj['lyric'] as string) : '';
        if (lyric.length === 0) {
          return null;
        }
        const r = new RawLyric();
        r.lyric = lyric;
        const tl = obj['tlyric'];
        r.translation = typeof tl === 'string' ? (tl as string) : null;
        return r;
      } catch (e) {
        // 解析失败，当纯文本处理
      }
    }
    const r = new RawLyric();
    r.lyric = s;
    return r;
  }

  /** 引擎冒烟测试 */
  static probeRun(): string {
    return probe(LxRuntime.host);
  }

  /** 跑内置自检脚本，验证契约层 / HTTP / 加解密全链路 */
  static async selfTest(): Promise<string> {
    try {
      const script = LxRuntime.readRaw('lx_selftest.js');
      if (script.length === 0) {
        return '自检脚本读取失败';
      }
      const err = LxRuntime.loadScript(script, '自检源');
      if (err.length > 0) {
        hilog.error(DOMAIN, TAG, 'selftest load failed: %{public}s', err);
        return `load 失败: ${err}`;
      }
      const url = await LxRuntime.musicUrl('kw',
        `{"songmid":"777","name":"测试","singer":"自检"}`, '320k');
      hilog.info(DOMAIN, TAG, 'selftest ok: %{public}s', url);
      return `ok ${url}`;
    } catch (e) {
      const ex = e as Error;
      hilog.error(DOMAIN, TAG, 'selftest failed: %{public}s', ex.message);
      return `失败: ${ex.message}`;
    }
  }

  // ── 宿主能力：C++ 侧同步回调进来 ──────────────────────────

  static host(op: string, a: string, b: string): string {
    if (op === 'ping') {
      return `pong:${a}`;
    }
    if (op === 'log') {
      hilog.info(DOMAIN, TAG, 'script: %{public}s', a);
      return '';
    }
    if (op === 'inited') {
      LxRuntime.sourceJson = a;
      hilog.info(DOMAIN, TAG, 'inited sources: %{public}s', a);
      return '';
    }
    if (op === 'updateAlert') {
      hilog.info(DOMAIN, TAG, 'updateAlert: %{public}s', a);
      return '';
    }
    if (op === 'send') {
      hilog.info(DOMAIN, TAG, 'send %{public}s', a);
      return '';
    }
    if (op === 'http') {
      LxRuntime.startHttp(a, b);
      return '';
    }
    if (op === 'httpCancel') {
      return '';
    }
    if (op === 'requestDone') {
      LxRuntime.finishRequest(a, b);
      return '';
    }
    if (op === 'crypto') {
      return LxRuntime.crypto(a, b);
    }
    return '';
  }

  private static finishRequest(seq: string, json: string): void {
    const cb = LxRuntime.pending.get(seq);
    if (cb === undefined) {
      return;
    }
    LxRuntime.pending.delete(seq);
    const done = new LxRequestDone();
    try {
      const obj = JSON.parse(json) as LxRequestDone;
      done.ok = obj.ok === true;
      done.err = typeof obj.err === 'string' ? obj.err : '';
      const data = obj.data;
      if (typeof data === 'string') {
        done.data = data;
      } else if (data !== null && data !== undefined) {
        done.data = JSON.stringify(data);
      }
    } catch (e) {
      done.ok = false;
      done.err = '返回值解析失败';
    }
    cb(done);
  }

  // ── HTTP ─────────────────────────────────────────────────

  /**
   * 把状态码 / 响应头 / 响应体打包成信封 JSON。
   * 契约层据此还原官方 lx.request 的 resp（statusCode / headers / body），
   * 脚本普遍直接读 resp.body.xxx 与 resp.headers.cookie，所以这两个字段必须忠实还原。
   */
  private static httpEnvelope(status: number, header: Object | undefined, text: string): string {
    const out: Record<string, string> = {};
    if (header !== undefined && header !== null) {
      const h = header as Record<string, Object>;
      for (const k of Object.keys(h)) {
        const v = h[k];
        const s = typeof v === 'string' ? v as string : JSON.stringify(v);
        out[k] = s;
        const lk = k.toLowerCase();
        if (out[lk] === undefined) {
          out[lk] = s;
        }
      }
    }
    return `{"status":${status},"headers":${JSON.stringify(out)},"body":${JSON.stringify(text)}}`;
  }

  private static startHttp(id: string, json: string): void {
    let payload: LxHttpPayload;
    try {
      payload = JSON.parse(json) as LxHttpPayload;
    } catch (e) {
      LxNativeDone(id, '请求参数解析失败', '');
      return;
    }
    LxRuntime.doHttp(id, payload);
  }

  private static async doHttp(id: string, payload: LxHttpPayload): Promise<void> {
    const req = http.createHttp();
    try {
      const opt = payload.options;
      const headers: Record<string, string> = {};
      let hasUa = false;
      if (opt !== undefined && opt !== null && opt.headers !== undefined && opt.headers !== null) {
        const raw = opt.headers;
        for (const k of Object.keys(raw)) {
          const v = raw[k];
          // 空值 header 会被底层丢弃甚至导致请求异常（脚本常用空 cookie 占位）
          if (v === undefined || v === null || String(v).length === 0) {
            continue;
          }
          headers[k] = String(v);
          if (k.toLowerCase() === 'user-agent') {
            hasUa = true;
          }
        }
      }
      // 部分接口（网易 eapi 等）无 UA 会返回空响应，给个默认移动端 UA
      if (!hasUa) {
        headers['User-Agent'] = MOBILE_UA;
      }
      // 强制拿未压缩的响应体：鸿蒙 http 客户端不会自动解压 br，脚本侧也拿不到原始字节
      if (headers['Accept-Encoding'] === undefined && headers['accept-encoding'] === undefined) {
        headers['Accept-Encoding'] = 'identity';
      }

      let method: http.RequestMethod = http.RequestMethod.GET;
      const m = (opt !== undefined && opt !== null && opt.method !== undefined ? opt.method : 'GET').toUpperCase();
      if (m === 'POST') {
        method = http.RequestMethod.POST;
      } else if (m === 'PUT') {
        method = http.RequestMethod.PUT;
      } else if (m === 'DELETE') {
        method = http.RequestMethod.DELETE;
      } else if (m === 'HEAD') {
        method = http.RequestMethod.HEAD;
      }

      let body: string | null = null;
      if (opt !== undefined && opt !== null && opt.form !== undefined && opt.form !== null) {
        const pairs: string[] = [];
        const form = opt.form;
        for (const k of Object.keys(form)) {
          pairs.push(`${encodeURIComponent(k)}=${encodeURIComponent(String(form[k]))}`);
        }
        body = pairs.join('&');
        if (headers['Content-Type'] === undefined) {
          headers['Content-Type'] = 'application/x-www-form-urlencoded';
        }
      } else if (opt !== undefined && opt !== null && opt.body !== undefined && opt.body !== null) {
        // 官方 lx.request 的 body 允许传对象，此时按 JSON 发送
        const rawBody = opt.body;
        if (typeof rawBody === 'object') {
          body = JSON.stringify(rawBody);
          if (headers['Content-Type'] === undefined) {
            headers['Content-Type'] = 'application/json';
          }
        } else {
          body = String(rawBody);
        }
      }

      const timeout = opt !== undefined && opt !== null && opt.timeout !== undefined ? opt.timeout : 15000;
      const options: http.HttpRequestOptions = {
        method: method,
        header: headers,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeout,
        readTimeout: timeout,
        usingCache: false,
      };
      if (body !== null) {
        options.extraData = body;
      }
      const resp = await req.request(payload.url, options);
      const text = typeof resp.result === 'string' ? resp.result as string : JSON.stringify(resp.result);
      hilog.info(DOMAIN, TAG, 'http %{public}s %{public}d len=%{public}d bodyLen=%{public}d %{public}s',
        method === http.RequestMethod.POST ? 'POST' : 'GET', resp.responseCode, text.length,
        body === null ? 0 : body.length, payload.url.substring(0, 90));
      if (resp.responseCode >= 400) {
        hilog.warn(DOMAIN, TAG, 'http %{public}d %{public}s', resp.responseCode, payload.url);
      }
      if (text.length === 0) {
        hilog.info(DOMAIN, TAG, 'empty body %{public}s respHeaders=%{public}s',
          payload.url, JSON.stringify(resp.header));
      }
      LxNativeDone(id, '', LxRuntime.httpEnvelope(resp.responseCode, resp.header, text));
    } catch (e) {
      const ex = e as Error;
      LxNativeDone(id, ex.message.length > 0 ? ex.message : '网络请求失败', '');
    } finally {
      req.destroy();
    }
  }

  // ── 加解密 ───────────────────────────────────────────────

  private static crypto(kind: string, payload: string): string {
    try {
      if (kind === 'md5') {
        return LxRuntime.md5(payload);
      }
      if (kind === 'aes') {
        return LxRuntime.aes(payload);
      }
      if (kind === 'rsa') {
        return LxRuntime.rsa(payload);
      }
      if (kind === 'random') {
        const n = parseInt(payload, 10);
        const rnd = cryptoFramework.createRandom();
        const blob = rnd.generateRandomSync(isNaN(n) ? 16 : n);
        return buffer.from(blob.data).toString('hex');
      }
      return `ERR:未知的加解密操作 ${kind}`;
    } catch (e) {
      const ex = e as Error;
      return `ERR:${ex.message.length > 0 ? ex.message : '加解密失败'}`;
    }
  }

  private static md5(payload: string): string {
    let data: Uint8Array;
    if (payload.startsWith('str:')) {
      data = utf8Bytes(payload.substring(4));
    } else {
      data = b64Decode(payload.substring(4));
    }
    const md = cryptoFramework.createMd('MD5');
    md.updateSync({ data: data });
    return buffer.from(md.digestSync().data).toString('hex');
  }

  private static aes(payload: string): string {
    const p = JSON.parse(payload) as AesPayload;
    const data = b64Decode(p.d);
    const key = b64Decode(p.k);
    const iv = p.iv.length > 0 ? b64Decode(p.iv) : new Uint8Array(0);

    // mode 可能是 'aes-128-cbc' 也可能被脚本截成 'cbc' / 'ecb'，两种都要认
    const m = p.m.toLowerCase();
    let mode = 'CBC';
    if (m.indexOf('ecb') >= 0) {
      mode = 'ECB';
    } else if (m.indexOf('ctr') >= 0) {
      mode = 'CTR';
    } else if (m.indexOf('gcm') >= 0) {
      mode = 'GCM';
    } else if (m.indexOf('ofb') >= 0) {
      mode = 'OFB';
    } else if (m.indexOf('cfb') >= 0) {
      mode = 'CFB';
    }
    const bits = key.length * 8;
    const alg = `AES${bits}`;
    const padding = mode === 'GCM' ? 'NoPadding' : 'PKCS7';
    const cipherName = `${alg}|${mode}|${padding}`;

    const symGen = cryptoFramework.createSymKeyGenerator(alg);
    const symKey = symGen.convertKeySync({ data: key });
    const cipher = cryptoFramework.createCipher(cipherName);
    let params: cryptoFramework.IvParamsSpec | null = null;
    if (iv.length > 0) {
      const ivSpec = { iv: { data: iv } } as cryptoFramework.IvParamsSpec;
      params = ivSpec;
    }
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, params);
    const out = cipher.doFinalSync({ data: data });
    return b64Encode(out.data);
  }

  private static rsa(payload: string): string {
    const p = JSON.parse(payload) as RsaPayload;
    const data = b64Decode(p.d);
    const keyText = p.k.trim();
    const body = keyText.replace(/-----[^-]+-----/g, '').replace(/\s/g, '');
    const der = b64Decode(body);

    let bits = 2048;
    const approx = der.length * 8 / 3;
    if (approx > 3800) {
      bits = 4096;
    } else if (approx > 1800) {
      bits = 2048;
    } else {
      bits = 1024;
    }
    const gen = cryptoFramework.createAsyKeyGenerator(`RSA${bits}`);
    const pair = gen.convertKeySync({ data: der }, null);
    const noPad = data.length === bits / 8;
    const cipherName = `RSA${bits}|${noPad ? 'NoPadding' : 'PKCS1'}`;
    const cipher = cryptoFramework.createCipher(cipherName);
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, pair.pubKey, null);
    const out = cipher.doFinalSync({ data: data });
    return b64Encode(out.data);
  }

  // ── 工具 ─────────────────────────────────────────────────

  private static readRaw(name: string): string {
    const ctx = LxRuntime.ctx;
    if (ctx === null) {
      return '';
    }
    const data: Uint8Array = ctx.resourceManager.getRawFileContentSync(name);
    return util.TextDecoder.create('utf-8').decodeToString(data);
  }
}

/** 原生层不感知 HTTP，结果要通过 emit 回灌 JS */
function LxNativeDone(id: string, err: string, body: string): void {
  try {
    emit('httpDone', id, err, body);
  } catch (e) {
    const ex = e as Error;
    hilog.error(DOMAIN, TAG, 'httpDone 回灌失败: %{public}s', ex.message);
  }
}
