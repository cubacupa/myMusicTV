import { C, D, F } from '../../common/Theme';
import { Quality, qualityName } from '../../model/Core';
import { Player, PlayerState } from '../../playback/Player';

/** 底部常驻播放条：当前歌名/歌手 + 进度 + 上一首/播放暂停/下一首 */
@Component
export struct PlayBar {
  @State st: PlayerState = new PlayerState();
  private listener: (s: PlayerState) => void = (s: PlayerState) => {
    this.st = s;
  };
  onOpenPlayer: () => void = () => {
  };

  aboutToAppear(): void {
    Player.inst.subscribe(this.listener);
  }

  aboutToDisappear(): void {
    Player.inst.unsubscribe(this.listener);
  }

  private progressRatio(): number {
    if (this.st.durationMs <= 0) {
      return 0;
    }
    return Math.min(1, this.st.positionMs / this.st.durationMs);
  }

  build() {
    Column() {
      Divider().color(C.Card).strokeWidth(1)
      Row({ space: D.l }) {
        Stack() {
          if (this.st.currentTrack() !== null && this.st.currentTrack()!.picURL !== null) {
            Image(this.st.currentTrack()!.picURL)
              .width(56)
              .height(56)
              .borderRadius(D.radiusSmall)
              .objectFit(ImageFit.Cover)
          } else {
            Column()
              .width(56)
              .height(56)
              .borderRadius(D.radiusSmall)
              .backgroundColor(C.Card)
          }
        }

        Column({ space: 4 }) {
          Text(this.st.currentTrack() === null ? '还没开始播放' : this.st.currentTrack()!.name)
            .fontSize(F.bodyLarge)
            .fontColor(C.TextPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: D.s }) {
            Text(this.st.currentTrack() === null ? '' : this.st.currentTrack()!.singer)
              .fontSize(F.caption)
              .fontColor(C.TextSecondary)
              .maxLines(1)
            if (this.st.quality !== null) {
              Text(qualityName(this.st.quality))
                .fontSize(11)
                .fontColor(C.QualityHires)
            }
            if (this.st.resolving) {
              Text('解析中…').fontSize(11).fontColor(C.Warning)
            }
            if (this.st.warning !== null) {
              Text(this.st.warning!)
                .fontSize(11)
                .fontColor(C.Warning)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Stack() {
          Image($r('app.media.ic_prev'))
            .width(25)
            .height(25)
            .fillColor(C.TextPrimary)
            .objectFit(ImageFit.Contain)
        }
        .width(48)
        .height(48)
        .borderRadius(999)
        .border({ width: 1.5, color: C.TextSecondary })
        .margin({ left: D.m, right: D.m })
        .focusable(true)
        .onClick(() => {
          Player.inst.prev();
        })

        Stack() {
          Image(this.st.isPlaying ? $r('app.media.ic_pause') : $r('app.media.ic_play'))
            .width(27)
            .height(27)
            .fillColor(C.BrandPrimary)
            .objectFit(ImageFit.Contain)
        }
        .width(48)
        .height(48)
        .borderRadius(999)
        .border({ width: 1.5, color: C.TextSecondary })
        .margin({ left: D.m, right: D.m })
        .focusable(true)
        .onClick(() => {
          Player.inst.toggle();
        })

        Stack() {
          Image($r('app.media.ic_next'))
            .width(25)
            .height(25)
            .fillColor(C.TextPrimary)
            .objectFit(ImageFit.Contain)
        }
        .width(48)
        .height(48)
        .borderRadius(999)
        .border({ width: 1.5, color: C.TextSecondary })
        .margin({ left: D.m, right: D.m })
        .focusable(true)
        .onClick(() => {
          Player.inst.next();
        })

        Stack() {
          Image($r('app.media.ic_fullscreen'))
            .width(24)
            .height(24)
            .fillColor(C.TextPrimary)
            .objectFit(ImageFit.Contain)
        }
        .width(48)
        .height(48)
        .borderRadius(999)
        .border({ width: 1.5, color: C.TextSecondary })
        .margin({ left: D.m, right: D.m })
        .focusable(true)
        .onClick(() => {
          this.onOpenPlayer();
        })
      }
      .width('100%')
      .height(72)
      .padding({ left: D.xxl, right: D.xxl })
      .alignItems(VerticalAlign.Center)

      // 进度条
      Row() {
        Row()
          .width(`${this.progressRatio() * 100}%`)
          .height(3)
          .backgroundColor(C.Progress)
      }
      .width('100%')
      .height(3)
      .backgroundColor(C.Card)
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
  }
}
