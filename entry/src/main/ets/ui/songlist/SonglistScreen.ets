import { C, D, F } from '../../common/Theme';
import { SourceID, Track, sourceName } from '../../model/Core';
import { SonglistInfo, SonglistOrder, SonglistTag, SonglistTagGroup } from '../../model/Catalog';
import { Songlists, SonglistService } from '../../source/SonglistCatalog';
import { Player } from '../../playback/Player';
import { MediaCard } from '../components/MediaCard';
import { Pill } from '../components/Pill';
import { TrackRow } from '../components/TrackRow';

const SONGLIST_SOURCES: SourceID[] = [SourceID.WY, SourceID.KW, SourceID.KG, SourceID.TX];

/** 歌单广场：平台 / 排序 / 分类标签 + 歌单网格，点开看曲目 */
@Component
export struct SonglistScreen {
  @State source: SourceID = SourceID.WY;
  @State orders: SonglistOrder[] = [];
  @State orderIndex: number = 0;
  @State tags: SonglistTag[] = [];
  @State tag: SonglistTag = SonglistTag.ALL;
  @State lists: SonglistInfo[] = [];
  @State loading: boolean = false;
  @State detailInfo: SonglistInfo | null = null;
  @State detailTracks: Track[] = [];
  @State loadingDetail: boolean = false;
  @State message: string = '';
  @State showAllTags: boolean = false;
  @State tagsOverflow: boolean = false;
  private tagViewportW: number = 0;
  private tagContentW: number = 0;
  private tagScroller: Scroller = new Scroller();
  private tagOffsets: number[] = [];
  private loadSeq: number = 0;
  onOpenPlayer: () => void = () => {
  };

  aboutToAppear(): void {
    this.pickSource(SourceID.WY);
  }

  private pickSource(s: SourceID): void {
    this.source = s;
    this.detailInfo = null;
    this.detailTracks = [];
    const svc = Songlists.serviceFor(s);
    this.orders = svc === null ? [] : svc.orders.slice();
    this.orderIndex = 0;
    this.tags = [SonglistTag.ALL];
    this.tag = SonglistTag.ALL;
    this.lists = [];
    this.loadTags(s);
    this.loadLists();
  }

  private async loadTags(s: SourceID): Promise<void> {
    const svc = Songlists.serviceFor(s);
    if (svc === null) {
      return;
    }
    const groups: SonglistTagGroup[] = await svc.fetchTags();
    if (this.source !== s) {
      return;
    }
    const out: SonglistTag[] = [SonglistTag.ALL];
    for (const g of groups) {
      for (const t of g.tags) {
        out.push(t);
      }
    }
    this.tags = out;
  }

  private async loadLists(): Promise<void> {
    const svc = Songlists.serviceFor(this.source);
    if (svc === null || this.orders.length === 0 || this.orderIndex >= this.orders.length) {
      this.lists = [];
      return;
    }
    const seq = ++this.loadSeq;
    const order = this.orders[this.orderIndex];
    const tag = this.tag;
    this.loading = true;
    this.message = '正在加载歌单…';
    const list = await svc.fetchRecommended(order, tag, 1);
    if (seq !== this.loadSeq) {
      return;
    }
    this.lists = this.dedupe(list);
    this.loading = false;
    this.message = this.lists.length === 0 ? '没有拉到歌单，换个平台试试' : `共 ${this.lists.length} 个歌单`;
  }

  private dedupe(list: SonglistInfo[]): SonglistInfo[] {
    const seen: string[] = [];
    const out: SonglistInfo[] = [];
    for (const info of list) {
      if (!seen.includes(info.id)) {
        seen.push(info.id);
        out.push(info);
      }
    }
    return out;
  }

  private pickOrder(idx: number): void {
    this.orderIndex = idx;
    this.loadLists();
  }

  private pickTag(t: SonglistTag): void {
    this.tag = t;
    this.showAllTags = false;
    this.loadLists();
    // 收起后把选中的标签滚到可见位置
    setTimeout(() => {
      this.scrollToTag(t);
    }, 200);
  }

  private scrollToTag(t: SonglistTag): void {
    if (this.showAllTags) {
      return;
    }
    let idx = -1;
    for (let i = 0; i < this.tags.length; i++) {
      if (this.tags[i].id === t.id && this.tags[i].name === t.name) {
        idx = i;
        break;
      }
    }
    if (idx < 0 || idx >= this.tagOffsets.length) {
      return;
    }
    const x = Math.max(0, this.tagOffsets[idx] - 24);
    this.tagScroller.scrollTo({ xOffset: x, yOffset: 0, animation: true } as ScrollOptions);
  }

  /** 标签行装不下时右侧出现展开按钮 */
  private updateTagsOverflow(): void {
    const overflow = this.tagViewportW > 0 && this.tagContentW > this.tagViewportW + 2;
    if (overflow !== this.tagsOverflow) {
      this.tagsOverflow = overflow;
    }
  }

  private async openDetail(info: SonglistInfo): Promise<void> {
    const svc = Songlists.serviceFor(info.source);
    if (svc === null) {
      return;
    }
    this.detailInfo = info;
    this.detailTracks = [];
    this.loadingDetail = true;
    const d = await svc.fetchDetail(info);
    if (this.detailInfo === null || this.detailInfo.id !== info.id) {
      return;
    }
    this.detailInfo = d.info;
    this.detailTracks = d.tracks;
    this.loadingDetail = false;
  }

  @Builder
  private detailView() {
    Column({ space: D.m }) {
      Row({ space: D.l }) {
        Stack() {
          if (this.detailInfo !== null && this.detailInfo!.picURL !== null
            && this.detailInfo!.picURL!.length > 0) {
            Image(this.detailInfo!.picURL)
              .width(96)
              .height(96)
              .borderRadius(D.radiusMedium)
              .objectFit(ImageFit.Cover)
          } else {
            Column()
              .width(96)
              .height(96)
              .borderRadius(D.radiusMedium)
              .backgroundColor(C.Card)
          }
        }

        Column({ space: D.xs }) {
          Text(this.detailInfo === null ? '' : this.detailInfo!.name)
            .fontSize(F.title)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TextPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.detailInfo === null ? '' : this.detailInfo!.author)
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
            .maxLines(1)
          Text(`${this.detailTracks.length} 首`)
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Pill({
          label: '播放全部',
          active: this.detailTracks.length > 0,
          onPick: () => {
            if (this.detailTracks.length > 0) {
              Player.inst.playQueue(this.detailTracks, 0);
            }
          },
        })
        Pill({
          label: '返回',
          onPick: () => {
            this.detailInfo = null;
            this.detailTracks = [];
          },
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.loadingDetail) {
        Text('正在打开歌单…')
          .fontSize(F.body)
          .fontColor(C.TextMuted)
          .layoutWeight(1)
      } else if (this.detailTracks.length > 0) {
        List({ space: 2 }) {
          ForEach(this.detailTracks, (t: Track, i: number) => {
            ListItem() {
              TrackRow({
                track: t,
                index: i,
                onPick: (track: Track, idx: number) => {
                  Player.inst.playQueue(this.detailTracks, idx);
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
        Text('这个歌单没有可播放的免费歌曲（VIP 已隐藏）')
          .fontSize(F.body)
          .fontColor(C.TextMuted)
          .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: D.xxl, right: D.xxl, top: D.l, bottom: D.l })
  }

  build() {
    Stack() {
      if (this.detailInfo !== null) {
        this.detailView()
      } else {
      Column({ space: D.s }) {
        Row({ space: D.s }) {
          ForEach(SONGLIST_SOURCES, (s: SourceID) => {
            Pill({
              label: sourceName(s),
              active: this.source === s,
              onPick: () => {
                this.pickSource(s);
              },
            })
          }, (s: SourceID) => s)
          Blank()
          Text(this.message)
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ right: D.s })
          ForEach(this.orders, (o: SonglistOrder, idx: number) => {
            Pill({
              label: o.name,
              active: this.orderIndex === idx,
              onPick: () => {
                this.pickOrder(idx);
              },
            })
          }, (o: SonglistOrder) => `${o.id}_${o.name}`)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 标签默认一行；装不下时右侧出现 chevron，点开在同一块背板上展开全部
        Row({ space: D.s }) {
          if (this.showAllTags) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.tags, (t: SonglistTag) => {
                Pill({
                  label: t.name,
                  active: this.tag.id === t.id && this.tag.name === t.name,
                  onPick: () => {
                    this.pickTag(t);
                  },
                })
                  .margin({ right: D.s, bottom: D.s })
              }, (t: SonglistTag) => `all_${t.id}_${t.name}`)
            }
            .layoutWeight(1)
            .padding({ top: D.s, left: D.s, right: D.s })
            .borderRadius(D.radiusMedium)
            .backgroundColor(C.Card)
            .onAreaChange((o: Area, n: Area) => {
              this.tagViewportW = Number(n.width);
              this.updateTagsOverflow();
            })
          } else {
            Scroll(this.tagScroller) {
              Row({ space: D.s }) {
                ForEach(this.tags, (t: SonglistTag, idx: number) => {
                  Pill({
                    label: t.name,
                    active: this.tag.id === t.id && this.tag.name === t.name,
                    onPick: () => {
                      this.pickTag(t);
                    },
                  })
                    .onAreaChange((o: Area, n: Area) => {
                      this.tagOffsets[idx] = Number(n.position.x);
                    })
                }, (t: SonglistTag) => `${t.id}_${t.name}`)
              }
              .onAreaChange((o: Area, n: Area) => {
                this.tagContentW = Number(n.width);
                this.updateTagsOverflow();
              })
            }
            .layoutWeight(1)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .onAreaChange((o: Area, n: Area) => {
              this.tagViewportW = Number(n.width);
              this.updateTagsOverflow();
            })
          }

          if (this.tagsOverflow || this.showAllTags) {
            Row() {
              Image(this.showAllTags ? $r('app.media.ic_chevron_up') : $r('app.media.ic_chevron_down'))
                .width(22)
                .height(22)
                .fillColor(C.TextPrimary)
            }
            .width(44)
            .height(44)
            .borderRadius(999)
            .border({ width: 1.5, color: C.TextSecondary })
            .justifyContent(FlexAlign.Center)
            .focusable(true)
            .onClick(() => {
              this.showAllTags = !this.showAllTags;
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (this.loading) {
          Text('加载中…')
            .fontSize(F.body)
            .fontColor(C.TextMuted)
            .layoutWeight(1)
        } else if (this.lists.length > 0) {
          Scroll() {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.lists, (info: SonglistInfo) => {
                MediaCard({
                  title: info.name,
                  picURL: info.picURL === null ? '' : info.picURL!,
                  subtitle: info.playCount === null ? '' : `▶ ${info.playCount}`,
                  onPick: () => {
                    this.openDetail(info);
                  },
                })
                  .width(132)
                  .margin({ right: D.m, bottom: D.m })
              }, (info: SonglistInfo) => `${info.source}_${info.id}`)
            }
            .width('100%')
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
        } else {
          Column({ space: D.m }) {
            Text('暂无歌单')
              .fontSize(F.title)
              .fontColor(C.TextPrimary)
            Text('换个平台或分类看看')
              .fontSize(F.body)
              .fontColor(C.TextMuted)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: D.xxl, right: D.xxl, bottom: D.l })
      }
    }
    .width('100%')
    .height('100%')
  }
}
