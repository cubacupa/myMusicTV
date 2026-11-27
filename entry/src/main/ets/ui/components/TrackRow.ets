import { C, D, F } from '../../common/Theme';
import { highestQuality, Quality, Track, qualityBadge, qualityColor, sourceColor, sourceName } from '../../model/Core';

/** 歌曲列表行：封面 + 标题 + 歌手/专辑 + 音源与音质角标 + 时长 */
@Component
export struct TrackRow {
  @Prop track: Track;
  @Prop index: number = 0;
  @State focused: boolean = false;
  onPick: (t: Track, i: number) => void = () => {
  };

  private badgeText(): string {
    const q = highestQuality(this.track.qualities);
    return q === null ? '' : qualityBadge(q);
  }

  private badgeColor(): string {
    const q = highestQuality(this.track.qualities);
    return q === null ? C.TextMuted : qualityColor(q);
  }

  build() {
    Row({ space: D.l }) {
      Text(`${this.index + 1}`)
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
        .width(28)
        .textAlign(TextAlign.Center)

      Stack() {
        if (this.track.picURL !== null && this.track.picURL.length > 0) {
          Image(this.track.picURL)
            .width(48)
            .height(48)
            .borderRadius(D.radiusSmall)
            .objectFit(ImageFit.Cover)
        } else {
          Column()
            .width(48)
            .height(48)
            .borderRadius(D.radiusSmall)
            .backgroundColor(C.Card)
        }
      }

      Column({ space: 4 }) {
        Text(this.track.name)
          .fontSize(F.bodyLarge)
          .fontColor(this.focused ? C.Focus : C.TextPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.track.subtitle)
          .fontSize(F.caption)
          .fontColor(C.TextSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(sourceName(this.track.source))
        .fontSize(11)
        .fontColor(sourceColor(this.track.source))
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .borderRadius(4)
        .borderWidth(1)
        .borderColor(sourceColor(this.track.source))

      if (this.track.qualities.length > 0) {
        Text(this.badgeText())
          .fontSize(11)
          .fontColor(this.badgeColor())
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(4)
          .borderWidth(1)
          .borderColor(this.badgeColor())
      }

      Text(this.track.intervalText)
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
        .width(46)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .height(64)
    .padding({ left: D.m, right: D.m })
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
      this.onPick(this.track, this.index);
    })
  }
}
