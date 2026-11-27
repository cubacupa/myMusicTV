import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { asNum, asObject, asStr } from '../common/Json';
import { NetEaseAuth } from './NetEaseAuth';

/**
 * 目录层付费判断：把「只能试听 / 需要会员」的歌曲在列表阶段隐藏。
 * 是否生效由 PayFilter.enabled 控制，默认关闭（列表展示全部歌曲），可在设置页打开。
 *
 * 各平台字段口径（已用真实接口校准）：
 * - 酷我：payInfo.listen_fragment=1 或 tpay=1 表示试听片段，其余可完整播放
 * - 网易云：fee 1=VIP，4=付费专辑；8 是「免费低音质」，仍算可听
 * - 酷狗：pay_type / price 大于 0 即付费；免费歌曲两者都是 0
 * - QQ：pay.pay_play=1 表示需会员/付费才能完整播放
 */
export class PayFilter {
  /** 是否启用付费过滤；默认关闭 */
  static enabled: boolean = false;
  private static ctx: common.UIAbilityContext | null = null;
  private static loaded: boolean = false;

  static init(ctx: common.UIAbilityContext): void {
    PayFilter.ctx = ctx;
    if (PayFilter.loaded) {
      return;
    }
    PayFilter.loaded = true;
    PayFilter.load();
  }

  static setEnabled(ctx: common.UIAbilityContext, enabled: boolean): void {
    PayFilter.ctx = ctx;
    PayFilter.enabled = enabled;
    PayFilter.save();
  }

  private static filePath(): string {
    return PayFilter.ctx === null ? '' : `${PayFilter.ctx.filesDir}/pay_filter.json`;
  }

  private static save(): void {
    const path = PayFilter.filePath();
    if (path.length === 0) {
      return;
    }
    const json: PayFilterJson = { enabled: PayFilter.enabled };
    try {
      const f = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(f.fd, JSON.stringify(json));
      } finally {
        fileIo.closeSync(f);
      }
    } catch (e) {
      // 写失败只影响下次启动是否记得该开关
    }
  }

  private static load(): void {
    const path = PayFilter.filePath();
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
      const j = JSON.parse(text) as PayFilterJson;
      PayFilter.enabled = j.enabled ?? false;
    } catch (e) {
      // 读失败按默认值（关闭）
    }
  }
}

interface PayFilterJson {
  enabled?: boolean;
}

export function isKuwoTrial(d: Record<string, Object> | null): boolean {
  if (!PayFilter.enabled || d === null) {
    return false;
  }
  const payInfo = asObject(d['payInfo']);
  if (payInfo !== null && asStr(payInfo['listen_fragment']) === '1') {
    return true;
  }
  return asStr(d['tpay']) === '1';
}

export function isNetEaseVip(d: Record<string, Object> | null): boolean {
  if (!PayFilter.enabled || d === null) {
    return false;
  }
  // 已登录且账号是黑胶 VIP：VIP 歌曲可完整播放，不再从列表里过滤
  if (NetEaseAuth.canPlayVip()) {
    return false;
  }
  const fee = asNum(d['fee'], 0);
  return fee === 1 || fee === 4;
}

export function isKugouVip(d: Record<string, Object> | null): boolean {
  if (!PayFilter.enabled || d === null) {
    return false;
  }
  const payType = d['PayType'] !== undefined ? d['PayType'] : d['pay_type'];
  if (asNum(payType, 0) > 0) {
    return true;
  }
  const price = d['Price'] !== undefined ? d['Price'] : d['price'];
  return asNum(price, 0) > 0;
}

export function isQqVip(d: Record<string, Object> | null): boolean {
  if (!PayFilter.enabled || d === null) {
    return false;
  }
  const pay = asObject(d['pay']);
  if (pay === null) {
    return false;
  }
  return asNum(pay['pay_play'], 0) === 1;
}
