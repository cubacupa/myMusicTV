import { inputMethod } from '@kit.IMEKit';
import { C, D, F } from '../../common/Theme';
import { SourceID, sourceName, Track } from '../../model/Core';
import { Catalogs } from '../../source/SearchCatalog';
import { Player } from '../../playback/Player';
import { TrackRow } from '../components/TrackRow';
import { LibraryStore } from '../../services/LibraryStore';
import { NetEaseAuth } from '../../source/NetEaseAuth';

const SEARCH_SOURCES: SourceID[] = [SourceID.WY, SourceID.KW, SourceID.KG, SourceID.TX];
const HOT_WORDS: string[] = ['周杰伦', '林俊杰', '陈奕迅', '粤语', '经典老歌', '纯音乐', '摇滚', 'ACG'];

/** 统一样式的胶囊 chip：热搜、历史、平台筛选共用 */
@Component
struct SearchChip {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  @State focused: boolean = false;
  onPick: () => void = () => {
  };

  build() {
    Text(this.label)
      .fontSize(F.body)
      .fontColor(this.selected ? C.BgDeep : C.TextPrimary)
      .padding({ left: D.l, right: D.l, top: 7, bottom: 7 })
      .borderRadius(999)
      .backgroundColor(this.selected ? C.BrandPrimary : C.Card)
      .borderWidth(2)
      .borderColor(this.focused ? C.FocusBorder : '#00000000')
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

@Component
export struct SearchScreen {
  @State keyword: string = '';
  @State results: Track[] = [];
  @State filter: SourceID | null = null;
  @State loading: boolean = false;
  @State searched: boolean = false;
  @State errorMsg: string = '';
  @State history: string[] = [];

  aboutToAppear(): void {
    this.history = [...LibraryStore.searchHistory];
  }

  private closeIme(): void {
    try {
      inputMethod.getController().stopInputSession().then(() => {
      }).catch(() => {
      });
    } catch (e) {
    }
  }

  private async doSearch(): Promise<void> {
    const kw = this.keyword.trim();
    if (kw.length === 0) {
      return;
    }
    this.closeIme();
    this.loading = true;
    this.searched = true;
    this.errorMsg = '';
    try {
      const list = await Catalogs.searchAll(kw, 1);
      this.results = list;
      this.loading = false;
      LibraryStore.addSearchKeyword(kw);
      this.history = [...LibraryStore.searchHistory];
    } catch (e) {
      this.loading = false;
      this.results = [];
      this.errorMsg = '搜索失败，检查一下网络';
    }
  }

  private searchFor(word: string): void {
    this.keyword = word;
    this.filter = null;
    this.doSearch();
  }

  private filtered(): Track[] {
    if (this.filter === null) {
      return this.results;
    }
    return this.results.filter((t: Track) => t.source === this.filter);
  }

  private playAt(idx: number): void {
    const list = this.filtered();
    if (idx >= 0 && idx < list.length) {
      Player.inst.playQueue(list, idx);
    }
  }

  @Builder
  private chipRow(label: string, words: string[]) {
    Column({ space: D.s }) {
      Text(label)
        .fontSize(F.caption)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.TextSecondary)
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(words, (w: string, i: number) => {
          SearchChip({
            label: w,
            selected: false,
            onPick: () => {
              this.searchFor(w);
            },
          })
            .margin({ right: D.s, bottom: D.s })
        }, (w: string, i: number) => `${label}_${i}_${w}`)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Row({ space: D.xl }) {
      // ── 左列：输入 + 热搜 + 历史 ──────────────────────────
      Column({ space: D.xl }) {
        Stack({ alignContent: Alignment.End }) {
          TextInput({ text: this.keyword, placeholder: '歌名 / 歌手 / 专辑' })
            .width('100%')
            .height(52)
            .fontSize(F.bodyLarge)
            .fontColor(C.TextPrimary)
            .placeholderColor(C.TextMuted)
            .placeholderFont({ size: F.body })
            .backgroundColor(C.Card)
            .borderRadius(D.radiusXLarge)
            .padding({ left: D.l, right: 58 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((v: string) => {
              this.keyword = v;
            })
            .onSubmit(() => {
              if (!this.loading) {
                this.doSearch();
              }
            })

          Row() {
            Image($r('app.media.ic_search'))
              .width(19)
              .height(19)
          }
          .width(36)
          .height(36)
          .borderRadius(999)
          .backgroundColor(this.loading ? C.CardElevated : C.BrandPrimary)
          .justifyContent(FlexAlign.Center)
          .margin({ right: D.s })
          .focusable(true)
          .onClick(() => {
            if (!this.loading) {
              this.doSearch();
            }
          })
        }
        .width('100%')

        this.chipRow('热搜', HOT_WORDS)

        if (this.history.length > 0) {
          Column({ space: D.s }) {
            Row() {
              Text('搜索历史')
                .fontSize(F.caption)
                .fontWeight(FontWeight.Medium)
                .fontColor(C.TextSecondary)
              Blank()
              Text('清空')
                .fontSize(F.caption)
                .fontColor(C.TextMuted)
                .padding({ left: D.s, right: D.s, top: 4, bottom: 4 })
                .focusable(true)
                .onClick(() => {
                  LibraryStore.clearSearchHistory();
                  this.history = [];
                })
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.history, (w: string, i: number) => {
                SearchChip({
                  label: w,
                  selected: false,
                  onPick: () => {
                    this.searchFor(w);
                  },
                })
                  .margin({ right: D.s, bottom: D.s })
              }, (w: string, i: number) => `his_${i}_${w}`)
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('30%')
      .height('100%')
      .alignItems(HorizontalAlign.Start)

      // ── 右列：筛选 + 结果 ────────────────────────────────
      Column({ space: D.m }) {
        Row({ space: D.s }) {
          SearchChip({
            label: '全部',
            selected: this.filter === null,
            onPick: () => {
              this.filter = null;
            },
          })
          ForEach(SEARCH_SOURCES, (s: SourceID) => {
            SearchChip({
              label: sourceName(s),
              selected: this.filter === s,
              onPick: () => {
                this.filter = s;
              },
            })
          }, (s: SourceID) => `fs_${s}`)
          Blank()
          if (this.searched && !this.loading) {
            Text(`${this.filtered().length} 首`)
              .fontSize(F.caption)
              .fontColor(C.TextMuted)
          }
        }
        .width('100%')
        .height(52)
        .alignItems(VerticalAlign.Center)

        if (this.loading) {
          Column({ space: D.s }) {
            Text('正在搜索…')
              .fontSize(F.body)
              .fontColor(C.TextSecondary)
            Text('四个平台并发请求，通常两三秒')
              .fontSize(F.caption)
              .fontColor(C.TextMuted)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.filtered().length > 0) {
          List({ space: 2 }) {
            ForEach(this.filtered(), (t: Track, i: number) => {
              ListItem() {
                TrackRow({
                  track: t,
                  index: i,
                  onPick: (track: Track, idx: number) => {
                    this.playAt(idx);
                  },
                })
              }
            }, (t: Track) => `r_${t.id}_${t.name}`)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
          .cachedCount(10)
        } else {
          Column({ space: D.s }) {
            Text(this.errorMsg.length > 0 ? this.errorMsg
              : (this.searched ? '没有可播放的免费结果' : '输入关键词开始搜索'))
              .fontSize(F.title)
              .fontColor(this.errorMsg.length > 0 ? C.Danger : C.TextPrimary)
              .textAlign(TextAlign.Center)
            Text(NetEaseAuth.canPlayVip()
              ? '已登录黑胶 VIP，网易云 VIP 歌曲可直接播放'
              : 'VIP / 试听歌曲已自动隐藏')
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
