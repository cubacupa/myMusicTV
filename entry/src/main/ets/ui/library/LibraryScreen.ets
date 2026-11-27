import { C, D, F } from '../../common/Theme';
import { Track } from '../../model/Core';
import { Playlist } from '../../model/Library';
import { LibraryStore } from '../../services/LibraryStore';
import { Player } from '../../playback/Player';
import { Pill } from '../components/Pill';
import { TrackRow } from '../components/TrackRow';

const TAB_FAVORITES: string = 'fav';
const TAB_HISTORY: string = 'history';

/** 歌单封面卡：最多 4 张封面拼 2x2 */
@Component
struct PlaylistCard {
  @Prop title: string = '';
  @Prop countText: string = '';
  @Prop covers: string[] = [];
  @State focused: boolean = false;
  onPick: () => void = () => {
  };

  @Builder
  private cell(idx: number) {
    Stack() {
      if (idx < this.covers.length && this.covers[idx].length > 0) {
        Image(this.covers[idx])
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
    .layoutWeight(1)
    .height('100%')
  }

  build() {
    Column({ space: 6 }) {
      Stack() {
        if (this.covers.length <= 1) {
          if (this.covers.length === 1) {
            Image(this.covers[0])
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
          } else {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(C.Card)
          }
        } else {
          Column() {
            Row() {
              this.cell(0)
              this.cell(1)
            }
            .layoutWeight(1)
            .width('100%')
            Row() {
              this.cell(2)
              this.cell(3)
            }
            .layoutWeight(1)
            .width('100%')
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .aspectRatio(1)
      .borderRadius(D.radiusMedium)
      .clip(true)

      Text(this.title)
        .fontSize(F.bodyLarge)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.focused ? C.Focus : C.TextPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Text(this.countText)
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
        .width('100%')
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

/** 新建歌单卡 */
@Component
struct CreatePlaylistCard {
  @State focused: boolean = false;
  onPick: () => void = () => {
  };

  build() {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(C.Card)
        Text('+')
          .fontSize(56)
          .fontColor(C.BrandPrimary)
      }
      .width('100%')
      .aspectRatio(1)
      .borderRadius(D.radiusMedium)
      .clip(true)

      Text('新建歌单')
        .fontSize(F.bodyLarge)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.BrandPrimary)
        .width('100%')
      Text('自定义名称')
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
        .width('100%')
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

/** 我的：收藏歌单 / 播放历史 */
@Component
export struct LibraryScreen {
  @State tab: string = TAB_FAVORITES;
  @State love: Playlist = Playlist.love();
  @State history: Playlist = Playlist.history();
  @State userLists: Playlist[] = [];
  @State all: Playlist[] = [];
  @State detail: Playlist | null = null;
  @State detailId: string = '';
  @State creating: boolean = false;
  @State newName: string = '';
  @State confirmClear: boolean = false;
  @State focusKey: string = '';
  private listener: () => void = () => {
    this.refresh();
  };
  onOpenPlayer: () => void = () => {
  };

  aboutToAppear(): void {
    this.refresh();
    LibraryStore.subscribe(this.listener);
  }

  aboutToDisappear(): void {
    LibraryStore.unsubscribe(this.listener);
  }

  private clonePlaylist(p: Playlist): Playlist {
    const out = new Playlist(p.id, p.name);
    out.updatedAt = p.updatedAt;
    out.tracks = p.tracks.slice();
    out.origin = p.origin;
    return out;
  }

  private refresh(): void {
    this.love = this.clonePlaylist(LibraryStore.love);
    this.history = this.clonePlaylist(LibraryStore.history);
    this.userLists = LibraryStore.userLists.map((p: Playlist) => this.clonePlaylist(p));
    const all: Playlist[] = [this.love];
    for (const p of this.userLists) {
      all.push(p);
    }
    this.all = all;
    let found: Playlist | null = null;
    for (const p of all) {
      if (this.detailId.length > 0 && p.id === this.detailId) {
        found = p;
      }
    }
    this.detail = found;
    if (found === null) {
      this.detailId = '';
    }
  }

  private coversOf(p: Playlist): string[] {
    const out: string[] = [];
    for (const t of p.tracks) {
      if (out.length >= 4) {
        break;
      }
      if (t.picURL !== null && t.picURL.length > 0) {
        out.push(t.picURL);
      }
    }
    return out;
  }

  private doCreate(): void {
    const name = this.newName.trim();
    if (name.length === 0) {
      return;
    }
    LibraryStore.createList(name);
    this.newName = '';
    this.creating = false;
  }

  @Builder
  private tabRow() {
    Row({ space: D.s }) {
      Text(`我的收藏 (${1 + this.userLists.length})`)
        .fontSize(F.body)
        .fontColor(this.tab === TAB_FAVORITES && this.detail === null ? C.BgDeep : C.TextPrimary)
        .padding({ left: D.l, right: D.l, top: 8, bottom: 8 })
        .borderRadius(D.radiusSmall)
        .backgroundColor(this.tab === TAB_FAVORITES && this.detail === null ? C.BrandPrimary : C.Card)
        .borderWidth(this.focusKey === 'tab-fav' ? 2 : 0)
        .borderColor(C.FocusBorder)
        .focusable(true)
        .onFocus(() => {
          this.focusKey = 'tab-fav';
        })
        .onBlur(() => {
          if (this.focusKey === 'tab-fav') {
            this.focusKey = '';
          }
        })
        .onClick(() => {
          this.tab = TAB_FAVORITES;
          this.detailId = '';
          this.detail = null;
          this.creating = false;
        })

      Text(`播放历史 (${this.history.tracks.length})`)
        .fontSize(F.body)
        .fontColor(this.tab === TAB_HISTORY && this.detail === null ? C.BgDeep : C.TextPrimary)
        .padding({ left: D.l, right: D.l, top: 8, bottom: 8 })
        .borderRadius(D.radiusSmall)
        .backgroundColor(this.tab === TAB_HISTORY && this.detail === null ? C.BrandPrimary : C.Card)
        .borderWidth(this.focusKey === 'tab-history' ? 2 : 0)
        .borderColor(C.FocusBorder)
        .focusable(true)
        .onFocus(() => {
          this.focusKey = 'tab-history';
        })
        .onBlur(() => {
          if (this.focusKey === 'tab-history') {
            this.focusKey = '';
          }
        })
        .onClick(() => {
          this.tab = TAB_HISTORY;
          this.detailId = '';
          this.detail = null;
          this.creating = false;
          this.confirmClear = false;
        })

      if (this.tab === TAB_FAVORITES && this.detail === null) {
        Pill({
          label: '+ 新建歌单',
          onPick: () => {
            this.creating = !this.creating;
          },
        })
      }
      if (this.tab === TAB_HISTORY && this.history.tracks.length > 0) {
        if (this.confirmClear) {
          Pill({
            label: '确认清空',
            active: true,
            onPick: () => {
              LibraryStore.clearHistory();
              this.confirmClear = false;
            },
          })
          Pill({
            label: '取消',
            onPick: () => {
              this.confirmClear = false;
            },
          })
        } else {
          Pill({
            label: '清空',
            danger: true,
            onPick: () => {
              this.confirmClear = true;
            },
          })
        }
      }
      Text('')
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private createRow() {
    Row({ space: D.m }) {
      TextInput({ text: this.newName, placeholder: '歌单名称' })
        .width(360)
        .height(48)
        .fontSize(F.bodyLarge)
        .fontColor(C.TextPrimary)
        .placeholderColor(C.TextMuted)
        .placeholderFont({ size: F.body })
        .backgroundColor(C.Card)
        .borderRadius(D.radiusMedium)
        .onChange((v: string) => {
          this.newName = v;
        })
        .onSubmit(() => {
          this.doCreate();
        })
      Pill({
        label: '创建',
        active: this.newName.trim().length > 0,
        onPick: () => {
          this.doCreate();
        },
      })
      Pill({
        label: '取消',
        onPick: () => {
          this.creating = false;
          this.newName = '';
        },
      })
      Text('')
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private playlistDetail() {
    Column({ space: D.m }) {
      Row({ space: D.l }) {
        Stack() {
          if (this.coversOf(this.detail!).length > 0) {
            Image(this.coversOf(this.detail!)[0])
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
          Text(this.detail === null ? '' : this.detail!.name)
            .fontSize(F.title)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TextPrimary)
            .maxLines(1)
          Text(`${this.detail === null ? 0 : this.detail!.tracks.length} 首`)
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Pill({
          label: '播放全部',
          active: this.detail !== null && this.detail!.tracks.length > 0,
          onPick: () => {
            if (this.detail !== null && this.detail!.tracks.length > 0) {
              Player.inst.playQueue(this.detail!.tracks, 0);
            }
          },
        })
        if (this.detail !== null && this.detail!.id !== Playlist.LOVE) {
          Pill({
            label: '删除歌单',
            danger: true,
            onPick: () => {
              if (this.detail !== null) {
                LibraryStore.deleteList(this.detail!.id);
              }
              this.detailId = '';
              this.detail = null;
            },
          })
        }
        Pill({
          label: '返回',
          onPick: () => {
            this.detailId = '';
            this.detail = null;
          },
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.detail !== null && this.detail!.tracks.length > 0) {
        List({ space: 2 }) {
          ForEach(this.detail!.tracks, (t: Track, i: number) => {
            ListItem() {
              TrackRow({
                track: t,
                index: i,
                onPick: (track: Track, idx: number) => {
                  if (this.detail !== null) {
                    Player.inst.playQueue(this.detail!.tracks, idx);
                  }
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
          Text('歌单还是空的')
            .fontSize(F.title)
            .fontColor(C.TextPrimary)
          Text('在播放页点 ♥ 收藏歌曲，或把歌单加进来')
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
  }

  @Builder
  private historyList() {
    Column({ space: D.m }) {
      Row({ space: D.m }) {
        Text('播放历史')
          .fontSize(F.title)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TextPrimary)
        Text('最近播放的 200 首自动记录')
          .fontSize(F.caption)
          .fontColor(C.TextMuted)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.history.tracks.length > 0) {
        List({ space: 2 }) {
          ForEach(this.history.tracks, (t: Track, i: number) => {
            ListItem() {
              TrackRow({
                track: t,
                index: i,
                onPick: (track: Track, idx: number) => {
                  Player.inst.playQueue(this.history.tracks, idx);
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
          Text('还没有播放记录')
            .fontSize(F.title)
            .fontColor(C.TextPrimary)
          Text('随便播一首歌就会出现在这里')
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
  }

  build() {
    Column({ space: D.s }) {
      this.tabRow()

      if (this.tab === TAB_FAVORITES) {
        if (this.detail !== null) {
          this.playlistDetail()
        } else {
          if (this.creating) {
            this.createRow()
          }
          Grid() {
            ForEach(this.all, (p: Playlist) => {
              GridItem() {
                PlaylistCard({
                  title: p.name,
                  countText: `${p.tracks.length} 首`,
                  covers: this.coversOf(p),
                  onPick: () => {
                    this.detailId = p.id;
                    this.detail = p;
                  },
                })
              }
            }, (p: Playlist) => p.id)
            GridItem() {
              CreatePlaylistCard({
                onPick: () => {
                  this.creating = true;
                },
              })
            }
          }
          .columnsTemplate('1fr 1fr 1fr 1fr')
          .columnsGap(D.m)
          .rowsGap(D.m)
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
        }
      } else {
        this.historyList()
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: D.xxl, right: D.xxl, bottom: D.l })
  }
}
