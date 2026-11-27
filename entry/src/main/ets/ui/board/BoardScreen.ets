import { C, D, F } from '../../common/Theme';
import { sourceName, SourceID, Track } from '../../model/Core';
import { BoardInfo } from '../../model/Catalog';
import { Boards, BoardService } from '../../source/BoardCatalog';
import { Player } from '../../playback/Player';
import { Pill } from '../components/Pill';
import { TrackRow } from '../components/TrackRow';

const BOARD_SOURCES: SourceID[] = [SourceID.KW, SourceID.WY, SourceID.KG, SourceID.TX];

/** 排行榜页：左列平台 + 榜单，右侧榜单歌曲 */
@Component
export struct BoardScreen {
  @State source: SourceID = SourceID.KW;
  @State boards: BoardInfo[] = [];
  @State selected: BoardInfo | null = null;
  @State tracks: Track[] = [];
  @State loadingTracks: boolean = false;
  @State message: string = '';
  @State focusKey: string = '';
  onOpenPlayer: () => void = () => {
  };

  aboutToAppear(): void {
    this.pickSource(SourceID.WY);
  }

  private service(): BoardService | null {
    return Boards.serviceFor(this.source);
  }

  private pickSource(s: SourceID): void {
    this.source = s;
    const svc = Boards.serviceFor(s);
    if (svc === null) {
      this.boards = [];
      this.selected = null;
      this.tracks = [];
      return;
    }
    this.boards = svc.list.slice();
    this.selected = this.boards.length > 0 ? this.boards[0] : null;
    this.tracks = [];
    this.loadBoards(svc, s);
    this.loadTracks();
  }

  private async loadBoards(svc: BoardService, s: SourceID): Promise<void> {
    const list = await svc.fetchBoards();
    if (this.source !== s) {
      return;
    }
    this.boards = list.slice();
  }

  private async loadTracks(): Promise<void> {
    const b = this.selected;
    if (b === null) {
      return;
    }
    const svc = Boards.serviceFor(b.source);
    if (svc === null) {
      return;
    }
    this.loadingTracks = true;
    this.message = '正在加载…';
    const list = await svc.fetchTracks(b.bangid, 1);
    if (this.selected !== b) {
      return;
    }
    this.tracks = list;
    this.loadingTracks = false;
    this.message = list.length === 0 ? '没有可播放的免费歌曲（VIP 已隐藏）' : `共 ${list.length} 首`;
  }

  private pickBoard(b: BoardInfo): void {
    this.selected = b;
    this.loadTracks();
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

  build() {
    Row({ space: D.xl }) {
      // 左：平台切换 + 榜单（两列）
      Column({ space: D.m }) {
        this.sourceRow()

        Grid() {
          ForEach(this.boards, (b: BoardInfo) => {
            GridItem() {
              Text(b.name)
                .fontSize(F.body)
                .fontWeight(this.selected !== null && this.selected!.id === b.id
                  ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.selected !== null && this.selected!.id === b.id
                  ? C.BrandPrimary : C.TextPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .padding({ left: D.m, right: D.m, top: 10, bottom: 10 })
                .borderRadius(D.radiusSmall)
                .backgroundColor(this.focusKey === `b-${b.id}` ? C.Card : '#00000000')
                .borderWidth(this.focusKey === `b-${b.id}` ? 2 : 0)
                .borderColor(C.FocusBorder)
                .focusable(true)
                .onFocus(() => {
                  this.focusKey = `b-${b.id}`;
                })
                .onBlur(() => {
                  if (this.focusKey === `b-${b.id}`) {
                    this.focusKey = '';
                  }
                })
                .onClick(() => {
                  this.pickBoard(b);
                })
            }
          }, (b: BoardInfo) => b.id)
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(D.s)
        .rowsGap(4)
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Auto)
      }
      .width('30%')
      .height('100%')

      // 右：榜单歌曲
      Column({ space: D.s }) {
        Text(this.message)
          .fontSize(F.caption)
          .fontColor(C.TextMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (this.loadingTracks) {
          Text('加载中…')
            .fontSize(F.body)
            .fontColor(C.TextMuted)
            .layoutWeight(1)
        } else if (this.tracks.length > 0) {
          List({ space: 2 }) {
            ForEach(this.tracks, (t: Track, i: number) => {
              ListItem() {
                TrackRow({
                  track: t,
                  index: i,
                  onPick: (track: Track, idx: number) => {
                    Player.inst.playQueue(this.tracks, idx);
                  },
                })
              }
            }, (t: Track) => `${t.id}_${t.name}`)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
          .cachedCount(6)
        } else {
          Column({ space: D.m }) {
            Text('暂无内容')
              .fontSize(F.title)
              .fontColor(C.TextPrimary)
            Text('VIP / 试听歌曲已自动隐藏')
              .fontSize(F.body)
              .fontColor(C.TextMuted)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
      }
      .layoutWeight(1)
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: D.xxl, right: D.xxl, bottom: D.l })
    .alignItems(VerticalAlign.Top)
  }
}
