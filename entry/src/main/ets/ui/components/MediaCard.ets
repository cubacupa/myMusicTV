import { C, D, F } from '../../common/Theme';

/** 海报卡：方形封面 + 标题 + 副标题，TV 焦点可选中 */
@Component
export struct MediaCard {
  @Prop title: string = '';
  @Prop picURL: string = '';
  @Prop subtitle: string = '';
  @State focused: boolean = false;
  onPick: () => void = () => {
  };

  build() {
    Column({ space: 6 }) {
      Stack() {
        if (this.picURL.length > 0) {
          Image(this.picURL)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(C.Card)
        }
      }
      .width('100%')
      .aspectRatio(1)
      .borderRadius(D.radiusMedium)
      .clip(true)

      Text(this.title)
        .fontSize(F.bodyLarge)
        .fontColor(this.focused ? C.Focus : C.TextPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(F.caption)
          .fontColor(C.TextMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width('100%')
    .padding(D.s)
    .borderRadius(D.radiusMedium)
    .backgroundColor(this.focused ? C.Card : '#00000000')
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
