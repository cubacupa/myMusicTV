/**
 * 设计 token：与原 Android 项目 ui/theme/Color.kt + Theme.kt 一一对应。
 * 改色只改这里，页面不写硬编码色值。
 */
export class C {
  // ── 表面 ──────────────────────────────────────────────
  static readonly BgDeep: string = '#0A0D14';
  static readonly BgPanel: string = '#14171F';
  static readonly Card: string = '#2A2D38';
  static readonly CardElevated: string = '#333744';

  // ── 品牌（单一色相，三级明度）──────────────────────────
  static readonly BrandPrimary: string = '#4ADE80';
  static readonly BrandBright: string = '#7EE7A4';
  static readonly BrandDim: string = '#594ADE80';

  // ── 交互态（语义别名）──────────────────────────────────
  static readonly Selected: string = '#4ADE80';
  static readonly Focus: string = '#7EE7A4';
  static readonly Progress: string = '#EA4ADE80';
  static readonly WaveformGhost: string = '#664ADE80';

  // ── 功能色 ────────────────────────────────────────────
  static readonly Danger: string = '#EF5A6F';
  static readonly Warning: string = '#E8B341';
  static readonly Info: string = '#61AFEF';

  // ── 文字 ──────────────────────────────────────────────
  static readonly TextPrimary: string = '#FFFFFF';
  static readonly TextSecondary: string = '#A0A0B0';
  static readonly TextMuted: string = '#6BFFFFFF';

  static readonly NavActiveBg: string = '#2EFFFFFF';
  static readonly NavInactiveBg: string = '#2A2D38';
  static readonly FocusBorder: string = '#7EE7A4';
  static readonly FocusFill: string = '#24FFFFFF';

  // ── 歌词 ──────────────────────────────────────────────
  static readonly LyricActive: string = '#7EE7A4';
  static readonly LyricIdle: string = '#888888';

  // ── 平台标识色 ────────────────────────────────────────
  static readonly SourceKw: string = '#F26D4D';
  static readonly SourceKg: string = '#1AB0F0';
  static readonly SourceTx: string = '#33CC8C';
  static readonly SourceWy: string = '#F24552';
  static readonly SourceMg: string = '#F28A1A';
  static readonly SourceLocal: string = '#8E8E93';

  // ── 音质角标色 ────────────────────────────────────────
  static readonly QualityHires: string = '#D99E21';
  static readonly QualityLossless: string = '#664DD9';
  static readonly QualityHq: string = '#1A8C6B';
  static readonly QualitySq: string = '#8E8E93';
}

/** 间距 / 圆角（vp），对应原项目 Dimens */
export class D {
  static readonly xs: number = 4;
  static readonly s: number = 8;
  static readonly m: number = 12;
  static readonly l: number = 16;
  static readonly xl: number = 24;
  static readonly xxl: number = 32;

  static readonly radiusSmall: number = 8;
  static readonly radiusMedium: number = 12;
  static readonly radiusLarge: number = 18;
  static readonly radiusXLarge: number = 28;
}

/** 字号（fp），对应原项目 WalkmanTypography */
export class F {
  static readonly display: number = 32;
  static readonly title: number = 22;
  static readonly bodyLarge: number = 16;
  static readonly body: number = 13;
  static readonly caption: number = 12;
}
