import { C, D, F } from '../../common/Theme';

/** 需要用矢量图标（而非文字字形）的按钮；文字字形在电视上会被 emoji 字体接管成彩色 */
export enum GlyphIcon {
  NONE = 0,
  PREV = 1,
  NEXT = 2,
  PLAY = 3,
  PAUSE = 4,
  QUEUE = 5,
}

/** 图标按钮：播放器/推荐页共用（@Prop 驱动，状态变化能刷新；@Builder 入参会被冻结）。 */
@Component
export struct GlyphButton {
  @Prop glyph: string = '';
  @Prop glyphSize: number = 22;
  /** 非 NONE 时用 SVG 图标，忽略 glyph */
  @Prop icon: GlyphIcon = GlyphIcon.NONE;
  @Prop iconSize: number = 22;
  /** 主操作（播放/暂停）：实心绿底 + 反白图标，尺寸比其他按钮大一圈 */
  @Prop accent: boolean = false;
  /** 激活态（单曲循环、随机）：图标变绿 + 绿色描边底 */
  @Prop active: boolean = false;
  /** 危险/红色（已喜欢）：仅图标变红 */
  @Prop danger: boolean = false;
  @State focused: boolean = false;
  onPick: () => void = () => {
  };

  private iconColor(): string {
    if (this.accent) {
      return C.BgDeep;
    }
    if (this.danger) {
      return C.Danger;
    }
    if (this.active) {
      return C.BrandBright;
    }
    return C.TextPrimary;
  }

  private iconRes(): Resource {
    if (this.icon === GlyphIcon.PREV) {
      return $r('app.media.ic_prev');
    }
    if (this.icon === GlyphIcon.NEXT) {
      return $r('app.media.ic_next');
    }
    if (this.icon === GlyphIcon.PLAY) {
      return $r('app.media.ic_play');
    }
    if (this.icon === GlyphIcon.QUEUE) {
      return $r('app.media.ic_queue');
    }
    return $r('app.media.ic_pause');
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.icon === GlyphIcon.NONE) {
        Text(this.glyph)
          .fontSize(this.glyphSize)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.iconColor())
      } else {
        Image(this.iconRes())
          .width(this.iconSize)
          .height(this.iconSize)
          .fillColor(this.iconColor())
          .objectFit(ImageFit.Contain)
      }
    }
    .width(this.accent ? 56 : 46)
    .height(this.accent ? 56 : 46)
    .borderRadius(999)
    .backgroundColor(this.accent ? C.BrandPrimary : (this.active ? '#334ADE80' : C.Card))
    .borderWidth(this.focused ? 2 : 0)
    .borderColor(C.FocusBorder)
    .focusable(true)
    .onFocus(() => {
      this.focused = true;
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      this.onPick();
    })
  }
}
