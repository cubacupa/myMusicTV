import { C, D, F } from '../../common/Theme';
import { BoardInfo, SonglistDetail, SonglistInfo } from '../../model/Catalog';
import { sourceColor, sourceName, SourceID, Track } from '../../model/Core';
import { Boards } from '../../source/BoardCatalog';
import { Songlists } from '../../source/SonglistCatalog';
import { Player, PlayerState } from '../../playback/Player';
import { LibraryStore } from '../../services/LibraryStore';
import { HeroItem, HomeState, HomeStore } from '../../services/HomeStore';
import { GlyphButton, GlyphIcon } from '../components/GlyphButton';
import { MediaCard } from '../components/MediaCard';
import { Pill } from '../components/Pill';
import { TrackRow } from '../components/TrackRow';

const WAVE_BARS: number[] = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
  14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27,
];

class DetailView {
  title: string = '';
  subtitle: string = '';
  picURL: string = '';
  source: SourceID = SourceID.KW;
  tracks: Track[] = [];

  constructor(title: string, subtitle: string, picURL: string, source: SourceID, tracks: Track[]) {
    this.title = title;
    this.subtitle = subtitle;
    this.picURL = picURL;
    this.source = source;
    this.tracks = tracks;
  }
}

/**
 * 推荐页：左「正在播放」面板 + 右「发现流」。
 * 数据由 HomeStore 聚合四个平台；点歌单/榜单在右栏就地展开曲目，不跳页。
 */
@Component
export struct RecommendScreen {
  @State home: HomeState = new HomeState();
  @State st: PlayerState = new PlayerState();
  @State detail: DetailView | null = null;
  @State loadingDetail: boolean = false;
  @State heroIndex: number = 0;
  @State playedCount: number = 0;
  @State lovedCount: number = 0;
  @State focusKey: string = '';
  private heroTimer: number = -1;
  private listener: (s: PlayerState) => void = (s: PlayerState) => {
    this.st = s;
  };
  private libListener: () => void = () => {
    this.refreshStats();
  };
  onOpenPlayer: () => void = () => {
  };
  onNavigate: (idx: number) => void = () => {
  };

  aboutToAppear(): void {
    Player.inst.subscribe(this.listener);
    LibraryStore.subscribe(this.libListener);
    this.refreshStats();
    this.loadHome(false);
    this.heroTimer = setInterval(() => {
      const n = this.home.heroes.length;
      if (n > 1) {
        this.heroIndex = (this.heroIndex + 1) % n;
      }
    }, 6000);
  }

  aboutToDisappear(): void {
    Player.inst.unsubscribe(this.listener);
    LibraryStore.unsubscribe(this.libListener);
    if (this.heroTimer !== -1) {
      clearInterval(this.heroTimer);
      this.heroTimer = -1;
    }
  }

  private refreshStats(): void {
    this.playedCount = LibraryStore.history.tracks.length;
    this.lovedCount = LibraryStore.love.tracks.length;
  }

  private async loadHome(force: boolean): Promise<void> {
    const data = await HomeStore.load(force);
    this.home = data.clone();
    this.heroIndex = 0;
  }

  private hero(): HeroItem | null {
    if (this.home.heroes.length === 0) {
      return null;
    }
    return this.home.heroes[this.heroIndex % this.home.heroes.length];
  }

  private heroTitle(): string {
    const h = this.hero();
    return h === null ? '' : h.songlist.name;
  }

  private heroSub(): string {
    const h = this.hero();
    if (h === null) {
      return '';
    }
    const plays = h.songlist.playCount;
    return plays !== null && plays.length > 0
      ? `${sourceName(h.source)} · ▶ ${plays}`
      : sourceName(h.source);
  }

  private heroPic(): string {
    const h = this.hero();
    if (h === null || h.songlist.picURL === null) {
      return '';
    }
    return h.songlist.picURL!;
  }

  private heroTint(): string {
    const h = this.hero();
    return h === null ? C.BrandPrimary : sourceColor(h.source);
  }

  private track(): Track | null {
    return this.st.currentTrack();
  }

  private trackName(): string {
    const t = this.track();
    return t === null ? '还没有在播放' : t.name;
  }

  private trackSinger(): string {
    const t = this.track();
    return t === null ? '从右边挑一张歌单开始' : t.singer;
  }

  private trackCover(): string {
    const t = this.track();
    if (t === null || t.picURL === null) {
      return '';
    }
    return t.picURL!;
  }

  private lyricLine(): string {
    if (this.st.lyrics.length === 0) {
      return this.st.resolving ? '解析中…' : '';
    }
    const i = this.st.lyricIndex;
    if (i < 0 || i >= this.st.lyrics.length) {
      return '';
    }
    return this.st.lyrics[i].text;
  }

  private progressRatio(): number {
    if (this.st.durationMs <= 0) {
      return 0;
    }
    return Math.min(1, this.st.positionMs / this.st.durationMs);
  }

  private fmt(ms: number): string {
    const total = Math.max(0, Math.floor(ms / 1000));
    const m = Math.floor(total / 60);
    const s = total % 60;
    return `${m < 10 ? '0' + m : m}:${s < 10 ? '0' + s : s}`;
  }

  private barHeight(i: number): number {
    if (!this.st.isPlaying) {
      return 3;
    }
    const phase = this.st.positionMs / 190.0;
    return 4 + Math.abs(Math.sin(phase + i * 0.55)) * 16;
  }

  private async openSonglist(info: SonglistInfo): Promise<void> {
    if (this.loadingDetail) {
      return;
    }
    this.loadingDetail = true;
    const svc = Songlists.serviceFor(info.source);
    let d: SonglistDetail | null = null;
    if (svc !== null) {
      d = await svc.fetchDetail(info);
    }
    const tracks: Track[] = d === null ? [] : d.tracks;
    const name = d === null ? info.name : d.info.name;
    const author = info.author.length > 0 ? info.author : sourceName(info.source);
    const pic = info.picURL === null ? '' : info.picURL!;
    this.detail = new DetailView(name, author, pic, info.source, tracks);
    this.loadingDetail = false;
  }

  private async openBoard(board: BoardInfo): Promise<void> {
    if (this.loadingDetail) {
      return;
    }
    this.loadingDetail = true;
    const svc = Boards.serviceFor(board.source);
    const tracks: Track[] = svc === null ? [] : await svc.fetchTracks(board.bangid, 1);
    this.detail = new DetailView(board.name, sourceName(board.source),
      board.picURL === null ? '' : board.picURL!, board.source, tracks);
    this.loadingDetail = false;
  }

  // ── 左：正在播放 + 统计 ─────────────────────────────────
  @Builder
  private nowPanel() {
    Column({ space: D.s }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.trackCover().length > 0) {
          Image(this.trackCover())
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
        } else {
          Column({ space: D.s }) {
            Text('♪')
              .fontSize(56)
              .fontColor(C.TextMuted)
            Text('暂无播放')
              .fontSize(F.caption)
              .fontColor(C.TextMuted)
          }
        }
      }
      .width(244)
      .height(244)
      .borderRadius(D.radiusLarge)
      .clip(true)
      .backgroundColor(C.Card)
      .borderWidth(this.focusKey === 'cover' ? 3 : 0)
      .borderColor(C.FocusBorder)
      .focusable(true)
      .onFocus(() => {
        this.focusKey = 'cover';
      })
      .onBlur(() => {
        if (this.focusKey === 'cover') {
          this.focusKey = '';
        }
      })
      .onClick(() => {
        this.onOpenPlayer();
      })

      Column({ space: 3 }) {
        Text(this.trackName())
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TextPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.trackSinger())
          .fontSize(F.caption)
          .fontColor(C.TextSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.lyricLine())
          .fontSize(F.caption)
          .fontColor(C.LyricIdle)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .height(18)
      }
      .width(244)
      .alignItems(HorizontalAlign.Center)

      Row({ space: 2 }) {
        ForEach(WAVE_BARS, (i: number) => {
          Column()
            .width(3)
            .height(this.barHeight(i))
            .borderRadius(2)
            .backgroundColor(this.st.isPlaying ? C.BrandPrimary : C.WaveformGhost)
        }, (i: number) => `w${i}`)
      }
      .width(244)
      .height(22)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      Column({ space: 3 }) {
        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('100%')
            .height(3)
            .borderRadius(2)
            .backgroundColor('#33FFFFFF')
          Row()
            .width(`${this.progressRatio() * 100}%`)
            .height(3)
            .borderRadius(2)
            .backgroundColor(C.Progress)
        }
        .width('100%')
        .height(3)

        Row() {
          Text(this.fmt(this.st.positionMs))
            .fontSize(10)
            .fontColor(C.TextMuted)
          Blank()
          Text(this.fmt(this.st.durationMs))
            .fontSize(10)
            .fontColor(C.TextMuted)
        }
        .width('100%')
      }
      .width(244)

      Row({ space: D.m }) {
        GlyphButton({
          icon: GlyphIcon.PREV,
          iconSize: 18,
          onPick: () => {
            Player.inst.prev();
          },
        })
        GlyphButton({
          icon: this.st.isPlaying ? GlyphIcon.PAUSE : GlyphIcon.PLAY,
          iconSize: 24,
          accent: true,
          onPick: () => {
            Player.inst.toggle();
          },
        })
        GlyphButton({
          icon: GlyphIcon.NEXT,
          iconSize: 18,
          onPick: () => {
            Player.inst.next();
          },
        })
      }
      .margin({ top: D.xs })
      .justifyContent(FlexAlign.Center)

      Row({ space: D.s }) {
        Row() {
          Text('已播')
            .fontSize(F.caption)
            .fontColor(C.TextSecondary)
          Blank()
          Text(`${this.playedCount}`)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TextPrimary)
          Text('›')
            .fontSize(16)
            .fontColor(C.TextMuted)
            .margin({ left: D.s })
        }
        .layoutWeight(1)
        .padding({ left: D.m, right: D.s, top: 10, bottom: 10 })
        .borderRadius(D.radiusMedium)
        .backgroundColor(C.Card)
        .borderWidth(this.focusKey === 's-played' ? 2 : 0)
        .borderColor(C.FocusBorder)
        .focusable(true)
        .onFocus(() => {
          this.focusKey = 's-played';
        })
        .onBlur(() => {
          if (this.focusKey === 's-played') {
            this.focusKey = '';
          }
        })
        .onClick(() => {
          this.onNavigate(5);
        })

        Row() {
          Text('收藏')
            .fontSize(F.caption)
            .fontColor(C.TextSecondary)
          Blank()
          Text(`${this.lovedCount}`)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TextPrimary)
          Text('›')
            .fontSize(16)
            .fontColor(C.TextMuted)
            .margin({ left: D.s })
        }
        .layoutWeight(1)
        .padding({ left: D.m, right: D.s, top: 10, bottom: 10 })
        .borderRadius(D.radiusMedium)
        .backgroundColor(C.Card)
        .borderWidth(this.focusKey === 's-love' ? 2 : 0)
        .borderColor(C.FocusBorder)
        .focusable(true)
        .onFocus(() => {
          this.focusKey = 's-love';
        })
        .onBlur(() => {
          if (this.focusKey === 's-love') {
            this.focusKey = '';
          }
        })
        .onClick(() => {
          this.onNavigate(5);
        })
      }
      .width('100%')
      .margin({ top: D.l })
    }
    .width(320)
    .height('100%')
    .padding({ top: 24, bottom: 24 })
    .alignItems(HorizontalAlign.Center)
  }

  // ── 右：发现流 ─────────────────────────────────────────
  @Builder
  private sectionHeader(title: string, tab: number) {
    Row({ space: D.s }) {
      Text(title)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TextPrimary)
        .layoutWeight(1)
      Pill({
        label: '查看全部',
        onPick: () => {
          this.onNavigate(tab);
        },
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private heroBanner() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 90,
          colors: [[this.heroTint(), 0.0], ['#990A0D14', 0.55], [C.BgDeep, 1.0]],
        })
      if (this.heroPic().length > 0) {
        Image(this.heroPic())
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .opacity(0.22)
      }
      Row({ space: D.l }) {
        Column({ space: 6 }) {
          Text(this.heroTitle())
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TextPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 4 }) {
            Text('▶')
              .fontSize(11)
              .fontColor(this.heroTint())
            Text('立即播放')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.heroTint())
          }
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .borderRadius(999)
          .backgroundColor(C.TextPrimary)
          .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.heroPic().length > 0) {
          Image(this.heroPic())
            .width(112)
            .height(112)
            .borderRadius(D.radiusMedium)
            .objectFit(ImageFit.Cover)
        }
      }
      .width('100%')
      .padding({ left: D.xl, right: D.xl, top: D.l, bottom: D.l })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(168)
    .borderRadius(D.radiusLarge)
    .clip(true)
    .borderWidth(this.focusKey === 'hero' ? 3 : 0)
    .borderColor(C.FocusBorder)
    .focusable(true)
    .onFocus(() => {
      this.focusKey = 'hero';
    })
    .onBlur(() => {
      if (this.focusKey === 'hero') {
        this.focusKey = '';
      }
    })
    .onClick(() => {
      const h = this.hero();
      if (h !== null) {
        this.openSonglist(h.songlist);
      }
    })
  }

  @Builder
  private heroDots() {
    Row({ space: 6 }) {
      ForEach(this.home.heroes, (h: HeroItem, i: number) => {
        Column()
          .width(i === this.heroIndex % Math.max(1, this.home.heroes.length) ? 18 : 8)
          .height(4)
          .borderRadius(2)
          .backgroundColor(i === this.heroIndex % Math.max(1, this.home.heroes.length)
            ? C.BrandPrimary : C.TextMuted)
          .opacity(i === this.heroIndex % Math.max(1, this.home.heroes.length) ? 1 : 0.45)
      }, (h: HeroItem, i: number) => `dot${i}_${h.songlist.source}_${h.songlist.id}`)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .height(10)
  }

  @Builder
  private songlistRow() {
    List({ space: D.s }) {
      ForEach(this.home.recommendations, (info: SonglistInfo) => {
        ListItem() {
          MediaCard({
            title: info.name,
            picURL: info.picURL === null ? '' : info.picURL!,
            subtitle: '',
            onPick: () => {
              this.openSonglist(info);
            },
          })
        }
        .width(132)
      }, (info: SonglistInfo) => `rec_${info.source}_${info.id}`)
    }
    .listDirection(Axis.Horizontal)
    .width('100%')
    .height(174)
    .scrollBar(BarState.Off)
    .cachedCount(6)
  }

  @Builder
  private boardRow() {
    List({ space: D.s }) {
      ForEach(this.home.boards, (b: BoardInfo) => {
        ListItem() {
          MediaCard({
            title: b.name,
            picURL: b.picURL === null ? '' : b.picURL!,
            subtitle: '',
            onPick: () => {
              this.openBoard(b);
            },
          })
        }
        .width(132)
      }, (b: BoardInfo) => `board_${b.source}_${b.id}`)
    }
    .listDirection(Axis.Horizontal)
    .width('100%')
    .height(174)
    .scrollBar(BarState.Off)
    .cachedCount(6)
  }

  @Builder
  private statTile(key: string, label: string, count: number) {
    Row({ space: D.m }) {
      Text(label)
        .fontSize(F.body)
        .fontWeight(FontWeight.Medium)
        .fontColor(C.TextSecondary)
      Blank()
      Text(`${count}`)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(C.TextPrimary)
      Text('›')
        .fontSize(16)
        .fontColor(C.TextMuted)
    }
    .layoutWeight(1)
    .height(52)
    .padding({ left: D.l, right: D.l })
    .borderRadius(D.radiusMedium)
    .backgroundColor(this.focusKey === key ? C.CardElevated : C.Card)
    .borderWidth(this.focusKey === key ? 2 : 0)
    .borderColor(C.FocusBorder)
    .focusable(true)
    .onFocus(() => {
      this.focusKey = key;
    })
    .onBlur(() => {
      if (this.focusKey === key) {
        this.focusKey = '';
      }
    })
    .onClick(() => {
      this.onNavigate(5);
    })
  }

  @Builder
  private emptyState() {
    Column({ space: D.m }) {
      Text('没有拉到推荐内容')
        .fontSize(18)
        .fontColor(C.TextPrimary)
      Text('网络波动时四个平台可能同时超时，点下面重试')
        .fontSize(F.caption)
        .fontColor(C.TextMuted)
      Pill({
        label: '重新加载',
        active: true,
        onPick: () => {
          this.home = new HomeState();
          this.home.isLoading = true;
          this.loadHome(true);
        },
      })
    }
    .width('100%')
    .height(420)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private recommendFeed() {
    Scroll() {
      Column({ space: D.m }) {
        if (this.home.isLoading && this.home.heroes.length === 0) {
          Column({ space: D.s }) {
            Text('正在从四个平台捞歌单…')
              .fontSize(F.body)
              .fontColor(C.TextSecondary)
            Column()
              .width('100%')
              .height(168)
              .borderRadius(D.radiusLarge)
              .backgroundColor(C.Card)
            Row({ space: D.s }) {
              ForEach([0, 1, 2, 3, 4, 5], (i: number) => {
                Column()
                  .width(132)
                  .height(132)
                  .borderRadius(D.radiusMedium)
                  .backgroundColor(C.Card)
              }, (i: number) => `sk${i}`)
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        } else if (this.hero() === null && this.home.recommendations.length === 0) {
          this.emptyState()
        } else {
          if (this.hero() !== null) {
            this.heroBanner()
            if (this.home.heroes.length > 1) {
              this.heroDots()
            }
          }
          if (this.home.recommendations.length > 0) {
            this.sectionHeader('推荐歌单', 3)
            this.songlistRow()
          }
          if (this.home.boards.length > 0) {
            this.sectionHeader('排行榜', 1)
            this.boardRow()
          }
        }
      }
      .width('100%')
      .padding({ bottom: D.l })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Auto)
    .align(Alignment.Top)
  }

  @Builder
  private detailPane() {
    Column({ space: D.m }) {
      Row({ space: D.m }) {
        if (this.detail !== null && this.detail!.picURL.length > 0) {
          Image(this.detail!.picURL)
            .width(72)
            .height(72)
            .borderRadius(D.radiusMedium)
            .objectFit(ImageFit.Cover)
        } else {
          Column()
            .width(72)
            .height(72)
            .borderRadius(D.radiusMedium)
            .backgroundColor(C.Card)
        }
        Column({ space: 3 }) {
          Text(this.detail === null ? '' : this.detail!.title)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C.TextPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.detail === null ? '' : this.detail!.subtitle)
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
            .maxLines(1)
          Text(`${this.detail === null ? 0 : this.detail!.tracks.length} 首可播放`)
            .fontSize(11)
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
        Pill({
          label: '返回',
          onPick: () => {
            this.detail = null;
          },
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.loadingDetail) {
        Text('正在打开…')
          .fontSize(F.body)
          .fontColor(C.TextMuted)
          .layoutWeight(1)
      } else if (this.detail !== null && this.detail!.tracks.length > 0) {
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
        .cachedCount(8)
      } else {
        Column({ space: D.s }) {
          Text('这个歌单没有可播放的免费歌曲')
            .fontSize(F.body)
            .fontColor(C.TextSecondary)
          Text('VIP / 试听歌曲已自动隐藏')
            .fontSize(F.caption)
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
    Row({ space: D.xl }) {
      this.nowPanel()
      Column() {
        if (this.detail !== null) {
          this.detailPane()
        } else {
          this.recommendFeed()
        }
      }
      .layoutWeight(1)
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: D.xl, right: D.xl, bottom: D.s })
    .alignItems(VerticalAlign.Top)
  }
}
