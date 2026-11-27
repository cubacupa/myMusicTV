import { C, D, F } from '../../common/Theme';

/** 通用胶囊按钮：TV 焦点描边 + 选中态填充。用自定义组件而非 @Builder，保证状态变化能刷新。 */
@Component
export struct Pill {
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop danger: boolean = false;
  @State focused: boolean = false;
  onPick: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(F.body)
      .fontColor(this.active ? C.BgDeep : (this.danger ? C.Danger : C.TextPrimary))
      .padding({ left: D.l, right: D.l, top: 8, bottom: 8 })
      .borderRadius(D.radiusSmall)
      .backgroundColor(this.active ? C.BrandPrimary : C.Card)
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
