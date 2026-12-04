import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { asNum, asObject, asStr } from '../common/Json';
import { EAPI_BASE_COOKIE, eapiPost } from './EapiTransport';
import { HttpRawResponse } from '../common/Http';

/** 已登录的网易云账号 */
export class NetEaseAccount {
  musicU: string = '';
  csrf: string = '';
  userId: string = '';
  nickname: string = '';
  /** 黑胶 VIP（决定搜索是否放开 VIP 歌曲） */
  vip: boolean = false;
  vipText: string = '';
}

interface NetEaseAccountJson {
  musicU?: string;
  csrf?: string;
  userId?: string;
  nickname?: string;
  vip?: boolean;
  vipText?: string;
}

/** 扫码轮询结果：801 等待扫码 / 802 待确认 / 803 成功 / 800 二维码过期 */
export class QrCheckResult {
  code: number = 0;
  message: string = '';
}

/**
 * 网易云扫码登录与登录态管理。
 * 老的 weapi /client/check 已失效，这里走 eapi：unikey → 二维码 → client/login 轮询。
 * 登录凭证 MUSIC_U 持久化到 filesDir/netease_account.json。
 */
export class NetEaseAuth {
  static account: NetEaseAccount = new NetEaseAccount();
  private static ctx: common.UIAbilityContext | null = null;

  static init(ctx: common.UIAbilityContext): void {
    NetEaseAuth.ctx = ctx;
    NetEaseAuth.load();
  }

  static isLoggedIn(): boolean {
    return NetEaseAuth.account.musicU.length > 0;
  }

  /** 是否应按 VIP 放开搜索与取址（必须是 VIP 账号，否则只是试听） */
  static canPlayVip(): boolean {
    return NetEaseAuth.isLoggedIn() && NetEaseAuth.account.vip;
  }

  static eapiCookie(): string {
    if (!NetEaseAuth.isLoggedIn()) {
      return EAPI_BASE_COOKIE;
    }
    const a = NetEaseAuth.account;
    const csrf = a.csrf.length > 0 ? `; __csrf=${a.csrf}` : '';
    return `${EAPI_BASE_COOKIE}; MUSIC_U=${a.musicU}${csrf}`;
  }

  /** 取二维码 key */
  static async qrKey(): Promise<string> {
    const resp = await eapiPost('/api/login/qrcode/unikey', JSON.stringify({ 'type': '3' }),
      NetEaseAuth.eapiCookie());
    const json = asObject(JSON.parse(resp.text) as Object);
    if (json === null) {
      return '';
    }
    return asStr(json['unikey']);
  }

  /** 二维码内容（手机网易云扫码即登录） */
  static qrText(key: string): string {
    return `https://music.163.com/login?codekey=${key}`;
  }

  /** 轮询扫码状态；803 时保存凭证并刷新账号信息 */
  static async qrCheck(key: string): Promise<QrCheckResult> {
    const out = new QrCheckResult();
    const resp: HttpRawResponse = await eapiPost('/api/login/qrcode/client/login',
      JSON.stringify({ 'key': key, 'type': '3' }), NetEaseAuth.eapiCookie());
    const json = asObject(JSON.parse(resp.text) as Object);
    if (json === null) {
      out.message = '响应解析失败';
      return out;
    }
    out.code = asNum(json['code'], 0);
    out.message = asStr(json['message']);
    if (out.code === 803) {
      const musicU = NetEaseAuth.pickCookie(resp.setCookies, 'MUSIC_U');
      if (musicU.length === 0) {
        out.code = 0;
        out.message = '登录成功但未拿到凭证，请重试';
        return out;
      }
      NetEaseAuth.account.musicU = musicU;
      NetEaseAuth.account.csrf = NetEaseAuth.pickCookie(resp.setCookies, '__csrf');
      NetEaseAuth.save();
      await NetEaseAuth.refreshAccount();
    }
    return out;
  }

  /** 拉取昵称与 VIP 状态；失败不影响已保存的凭证 */
  static async refreshAccount(): Promise<void> {
    if (!NetEaseAuth.isLoggedIn()) {
      return;
    }
    try {
      const resp = await eapiPost('/api/nuser/account/get', '{}', NetEaseAuth.eapiCookie());
      const json = asObject(JSON.parse(resp.text) as Object);
      const profile = json === null ? null : asObject(json['profile']);
      if (profile !== null) {
        NetEaseAuth.account.nickname = asStr(profile['nickname']);
        NetEaseAuth.account.userId = asStr(profile['userId']);
      }
    } catch (e) {
      // 昵称拉不到不影响使用
    }
    try {
      const resp = await eapiPost('/api/music-vip-membership/client/vip/info', '{}', NetEaseAuth.eapiCookie());
      const json = asObject(JSON.parse(resp.text) as Object);
      const data = json === null ? null : asObject(json['data']);
      if (data !== null) {
        // 到期时间在 associator(黑胶) / musicPackage(音乐包) 里，顶层没有 expireTime；
        // redVipLevel 只表示历史开通过，不能作为有效会员判断
        const now = Date.now();
        const assoc = asObject(data['associator']);
        const pkg = asObject(data['musicPackage']);
        const assocActive = assoc !== null && asNum(assoc['expireTime'], 0) > now;
        const pkgActive = pkg !== null && asNum(pkg['expireTime'], 0) > now;
        NetEaseAuth.account.vip = assocActive || pkgActive;
        if (assocActive) {
          NetEaseAuth.account.vipText = '黑胶 VIP';
        } else if (pkgActive) {
          NetEaseAuth.account.vipText = '音乐包（VIP 歌曲可播，无损需黑胶）';
        } else {
          NetEaseAuth.account.vipText = 'VIP 已过期，VIP 歌曲仅 128k';
        }
      }
    } catch (e) {
      NetEaseAuth.account.vipText = 'VIP 状态未知';
    }
    NetEaseAuth.save();
  }

  static logout(): void {
    NetEaseAuth.account = new NetEaseAccount();
    NetEaseAuth.save();
  }

  private static pickCookie(cookies: string[], name: string): string {
    const re = new RegExp(`${name}=([^;]+)`);
    for (const c of cookies) {
      const m = c.match(re);
      if (m !== null && m.length > 1) {
        return m[1];
      }
    }
    return '';
  }

  private static filePath(): string {
    return NetEaseAuth.ctx === null ? '' : `${NetEaseAuth.ctx.filesDir}/netease_account.json`;
  }

  private static save(): void {
    const path = NetEaseAuth.filePath();
    if (path.length === 0) {
      return;
    }
    const a = NetEaseAuth.account;
    const json: NetEaseAccountJson = {
      musicU: a.musicU, csrf: a.csrf, userId: a.userId,
      nickname: a.nickname, vip: a.vip, vipText: a.vipText,
    };
    try {
      const f = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(f.fd, JSON.stringify(json));
      } finally {
        fileIo.closeSync(f);
      }
    } catch (e) {
      // 写失败仅影响下次启动的登录态
    }
  }

  private static load(): void {
    const path = NetEaseAuth.filePath();
    if (path.length === 0) {
      return;
    }
    try {
      const f = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      let text = '';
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
      if (text.length === 0) {
        return;
      }
      const j = JSON.parse(text) as NetEaseAccountJson;
      const a = new NetEaseAccount();
      a.musicU = j.musicU ?? '';
      a.csrf = j.csrf ?? '';
      a.userId = j.userId ?? '';
      a.nickname = j.nickname ?? '';
      a.vip = j.vip ?? false;
      a.vipText = j.vipText ?? '';
      NetEaseAuth.account = a;
    } catch (e) {
      // 首次运行无文件
    }
  }
}
