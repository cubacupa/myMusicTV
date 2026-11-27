export type LxHostCallback = (op: string, a: string, b: string) => string;

/** 冒烟测试：跑几段 JS 并回调宿主，返回诊断 JSON */
export const probe: (host: LxHostCallback) => string;

/** 执行脚本（用户源或前置契约层），返回空串表示成功 */
export const runScript: (host: LxHostCallback, source: string) => string;

/** 取脚本 init 时上报的源信息 JSON */
export const sources: () => string;

/** 触发 JS 侧事件 __lx_emit__(name, a, b, c) */
export const emit: (name: string, a: string, b: string, c: string) => string;
