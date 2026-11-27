import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { buffer } from '@kit.ArkTS';
import { Http, HttpRawResponse } from '../common/Http';

/**
 * 网易云 eapi 加密与传输（取址、扫码登录共用）。
 *
 * 明文按 `路径-分隔串-载荷-分隔串-摘要` 拼好，AES-128-ECB/PKCS7 加密后 hex 大写作为 params。
 * 摘要 = md5('nobody' + 路径 + 'use' + 载荷 + 'md5forencrypt')。
 */
export const EAPI_KEY: string = 'e82ckenh8dichen8';
export const EAPI_SEP: string = '-36cd479b6b5-';
export const EAPI_HOST: string = 'https://interface.music.163.com';
export const EAPI_UA: string = 'NeteaseMusic/9.1.65 (iPhone; iOS 15.0; Scale/3.00)';
/** 匿名基础 cookie；登录后由 NetEaseAuth 追加 MUSIC_U */
export const EAPI_BASE_COOKIE: string = 'os=ios; appver=9.1.65; osver=15.0; deviceId=walkmantv';

function bytesOf(s: string): Uint8Array {
  return new Uint8Array(buffer.from(s, 'utf8').buffer);
}

function toHex(data: Uint8Array): string {
  const table: string = '0123456789abcdef';
  let out: string = '';
  for (let i = 0; i < data.length; i++) {
    const b = data[i];
    out += table.charAt(b >> 4) + table.charAt(b & 15);
  }
  return out;
}

export class EapiCrypto {
  static md5Hex(text: string): string {
    const md = cryptoFramework.createMd('MD5');
    md.updateSync({ data: bytesOf(text) });
    return toHex(md.digestSync().data as Uint8Array);
  }

  static aesEcbHex(text: string): string {
    const keyBytes = bytesOf(EAPI_KEY);
    const gen = cryptoFramework.createSymKeyGenerator('AES128');
    const key = gen.convertKeySync({ data: keyBytes });
    const cipher = cryptoFramework.createCipher('AES128|ECB|PKCS7');
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, null);
    const enc = cipher.doFinalSync({ data: bytesOf(text) });
    return toHex(enc.data as Uint8Array).toUpperCase();
  }

  /** 生成 eapi 的 params 参数 */
  static params(apiPath: string, payload: string): string {
    const digest = EapiCrypto.md5Hex('nobody' + apiPath + 'use' + payload + 'md5forencrypt');
    const raw = apiPath + EAPI_SEP + payload + EAPI_SEP + digest;
    return EapiCrypto.aesEcbHex(raw);
  }
}

/** POST 一个 eapi 接口；apiPath 以 /api/ 开头，返回正文与 Set-Cookie */
export async function eapiPost(apiPath: string, payload: string, cookie: string): Promise<HttpRawResponse> {
  const form = `params=${encodeURIComponent(EapiCrypto.params(apiPath, payload))}`;
  return Http.postFormRaw(EAPI_HOST + '/eapi' + apiPath, form, {
    'User-Agent': EAPI_UA,
    'Cookie': cookie,
    'Referer': 'https://music.163.com/',
  });
}
