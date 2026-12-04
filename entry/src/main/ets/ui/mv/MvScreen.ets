import { C, D, F } from '../../common/Theme';
import { BoardInfo } from '../../model/Catalog';
import { sourceName, SourceID, Track } from '../../model/Core';
import { Boards, BoardService } from '../../source/BoardCatalog';
import { Pill } from '../components/Pill';

/**
 * MV 页：把各平台热门榜单里带 MV 标识的歌曲筛出来单独成列，
 * 点卡片直接进播放页起视频（PlayerScreen 的 MV 视频层）。
 * 榜单数据在目录阶段已写入 extras['mvId']，这里只做筛选与聚合。
 */
@Component
export struct MvScreen {
  @State source: SourceID = SourceID.WY;
  @State tracks: Track[] = [];
  @State loading: boolean = false;
  @State message: string = '';
  @State focusKey: string = '';
  onPlayMv: (tracks: Track[], index: number) => void = () => {
  };

  aboutToAppear(): void {
    this.pickSource(SourceID.WY);
  }

  private pickSource(s: SourceID): void {
    this.source = s;
    this.load(s);
  }

  /** 聚合该平台前三个榜单，按 id 去重后只留带 MV 的歌 */
  private async load(s: SourceID): Promise<void> {
    const svc: BoardService | null = Boards.serviceFor(s);
    if (svc === null) {
      this.tracks = [];
      this.message = '这个平台暂无 MV 数据';
      return;
    }
    this.loading = true;
    this.tracks = [];
    this.message = '正在从热门榜单里找带 MV 的歌…';
    try {
      const boards: BoardInfo[] = svc.list.slice(0, 3);
      const lists: Track[][] = await Promise.all(
        boards.map((b: BoardInfo): Promise<Track[]> => svc.fetchTracks(b.bangid, 1)));
      if (this.source !== s) {
        return;
      }
      const seen: Map<string, boolean> = new Map();
      const out: Track[] = [];
      for (const list of lists) {
        for (const t of list) {
          if (!t.hasMv || seen.has(t.id)) {
            continue;
          }
          seen.set(t.id, true);
          out.push(t);
        }
      }
      this.tracks = out;
      this.loading = false;
      this.message = out.length > 0
        ? `共 ${out.length} 首带 MV · 点卡片直接播放`
        : '这几个榜单里没有带 MV 的歌，换个平台试试';
    } catch (e) {
      if (this.source !== s) {
        return;
      }
      this.tracks = [];
      this.loading = false;
      this.message = '加载失败，请检查网络后重试';
    }
  }

  private trackCover(t: Track): string {
    return t.picURL === null || t.picURL.length === 0 ? '' : t.picURL;
  }

  @Builder
  private sourceRow() {
    Row({ space: D.s }) {
      Pill({
        label: sourceName(SourceID.WY),
        active: this.source === SourceID.WY,
        onPick: () => {
          this.pickSource(SourceID.WY);
        },
      })
      Pill({
        label: sourceName(SourceID.KW),
        active: this.source === SourceID.KW,
        onPick: () => {
          this.pickSource(SourceID.KW);
        },
      })
      Pill({
        label: sourceName(SourceID.KG),
        active: this.source === SourceID.KG,
        onPick: () => {
          this.pickSource(SourceID.KG);
        },
      })
      Pill({
        label: sourceName(SourceID.TX),
        active: this.source === SourceID.TX,
        onPick: () => {
          this.pickSource(SourceID.TX);
        },
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private mvCard(t: Track, i: number) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.trackCover(t).length > 0) {
          Image(this.trackCover(t))
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(C.Card)
        }
        Text('MV')
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .borderRadius(4)
          .backgroundColor('#CC000000')
          .margin({ left: D.s, top: D.s })
      }
      .width('100%')
      .aspectRatio(1)
      .borderRadius(D.radiusMedium)
      .clip(true)

      Text(t.name)
        .fontSize(F.bodyLarge)
        .fontColor(this.focusKey === `mv-${i}` ? C.Focus : C.TextPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Text(t.singer)
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .padding(D.s)
    .borderRadius(D.radiusMedium)
    .backgroundColor(this.focusKey === `mv-${i}` ? C.Card : '#00000000')
    .borderWidth(this.focusKey === `mv-${i}` ? 2 : 0)
    .borderColor(C.FocusBorder)
    .focusable(true)
    .onFocus(() => {
      this.focusKey = `mv-${i}`;
    })
    .onBlur(() => {
      if (this.focusKey === `mv-${i}`) {
        this.focusKey = '';
      }
    })
    .onClick(() => {
      this.onPlayMv(this.tracks, i);
    })
  }

  build() {
    Column({ space: D.m }) {
      this.sourceRow()

      Text(this.message)
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.loading) {
        Column({ space: D.s }) {
          Text('加载中…')
            .fontSize(F.body)
            .fontColor(C.TextSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.tracks.length > 0) {
        Grid() {
          ForEach(this.tracks, (t: Track, i: number) => {
            GridItem() {
              this.mvCard(t, i)
            }
          }, (t: Track, i: number) => `${i}_${t.id}`)
        }
        .columnsTemplate('1fr 1fr 1fr 1fr 1fr 1fr')
        .columnsGap(D.m)
        .rowsGap(D.m)
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
        .cachedCount(12)
      } else {
        Column({ space: D.s }) {
          Text('暂无 MV 歌曲')
            .fontSize(F.title)
            .fontColor(C.TextPrimary)
          Text('换一个平台，或稍后再试')
            .fontSize(F.body)
            .fontColor(C.TextMuted)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: D.xxl, right: D.xxl, bottom: D.l })
    .alignItems(HorizontalAlign.Start)
  }
}
