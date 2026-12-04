import { common } from '@kit.AbilityKit';
import { C, D, F } from '../common/Theme';
import { Track } from '../model/Core';
import { Player } from '../playback/Player';
import { PlayBar } from '../ui/components/PlayBar';
import { SearchScreen } from '../ui/search/SearchScreen';
import { RecommendScreen } from '../ui/recommend/RecommendScreen';
import { BoardScreen } from '../ui/board/BoardScreen';
import { MvScreen } from '../ui/mv/MvScreen';
import { SonglistScreen } from '../ui/songlist/SonglistScreen';
import { LibraryScreen } from '../ui/library/LibraryScreen';
import { PlayerScreen } from '../ui/player/PlayerScreen';
import { LxRuntime } from '../services/LxRuntime';
import { SettingsScreen } from '../ui/settings/SettingsScreen';
import { ScriptManager } from '../services/ScriptManager';
import { LibraryStore } from '../services/LibraryStore';
import { NetEaseAuth } from '../source/NetEaseAuth';
import { PayFilter } from '../source/PayFilter';

class NavItem {
  key: string = '';
  label: string = '';

  constructor(key: string, label: string) {
    this.key = key;
    this.label = label;
  }
}

const NAVS: NavItem[] = [
  new NavItem('home', '推荐'),
  new NavItem('board', '排行榜'),
  new NavItem('mv', 'MV'),
  new NavItem('songlist', '歌单'),
  new NavItem('search', '搜索'),
  new NavItem('library', '我的'),
  new NavItem('settings', '设置'),
];

@Entry
@Component
struct Index {
  @State current: number = 0;
  @State focusNav: number = -1;
  @State showPlayer: boolean = false;

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    LibraryStore.init(ctx);
    NetEaseAuth.init(ctx);
    NetEaseAuth.refreshAccount();
    PayFilter.init(ctx);
    Player.inst.historySink = (t: Track) => {
      LibraryStore.recordHistory(t);
    };
    Player.inst.init(ctx);
    this.bootLx(ctx);
  }

  private async bootLx(ctx: common.UIAbilityContext): Promise<void> {
    await LxRuntime.init(ctx);
    await LxRuntime.selfTest();
    await ScriptManager.boot(ctx);
  }

  onBackPress(): boolean {
    if (this.showPlayer) {
      this.showPlayer = false;
      return true;
    }
    return false;
  }

  @Builder
  navBar() {
    Row() {
      Row({ space: D.m }) {
        Image($r('app.media.foreground'))
          .width(30)
          .height(30)
        Text('如意听')
          .fontSize(F.title)
          .fontWeight(FontWeight.Bold)
          .fontColor(C.TextPrimary)
      }
      .margin({ right: D.xxl })

      Row({ space: D.s }) {
        ForEach(NAVS, (item: NavItem, idx: number) => {
          Text(item.label)
            .fontSize(F.bodyLarge)
            .fontWeight(this.current === idx || this.focusNav === idx ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.current === idx ? C.BgDeep : C.TextPrimary)
            .padding({ left: D.xl, right: D.xl, top: 10, bottom: 10 })
            .borderRadius(D.radiusXLarge)
            .backgroundColor(this.current === idx ? C.Selected : C.NavInactiveBg)
            .borderWidth(2)
            .borderColor(this.focusNav === idx ? C.Focus : '#00000000')
            .focusable(true)
            .onFocus(() => {
              this.focusNav = idx;
            })
            .onBlur(() => {
              if (this.focusNav === idx) {
                this.focusNav = -1;
              }
            })
            .onClick(() => {
              this.current = idx;
            })
        }, (item: NavItem) => item.key)
      }
      .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: D.xxl, right: D.xxl, top: D.l, bottom: D.l })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack() {
      Column() {
        this.navBar()

        Stack() {
          if (this.current === 0) {
            RecommendScreen({
              onOpenPlayer: () => {
                this.showPlayer = true;
              },
              onNavigate: (idx: number) => {
                this.current = idx;
              },
            })
          } else if (this.current === 1) {
            BoardScreen({
              onOpenPlayer: () => {
                this.showPlayer = true;
              },
            })
          } else if (this.current === 2) {
            MvScreen({
              onPlayMv: (tracks: Track[], idx: number) => {
                Player.inst.setQueueForMv(tracks, idx);
                this.showPlayer = true;
              },
            })
          } else if (this.current === 3) {
            SonglistScreen({
              onOpenPlayer: () => {
                this.showPlayer = true;
              },
            })
          } else if (this.current === 4) {
            SearchScreen()
          } else if (this.current === 5) {
            LibraryScreen({
              onOpenPlayer: () => {
                this.showPlayer = true;
              },
            })
          } else if (this.current === 6) {
            SettingsScreen()
          } else {
            Column({ space: D.m }) {
              Text(NAVS[this.current].label)
                .fontSize(F.display)
                .fontColor(C.TextPrimary)
              Text('这一页还在搬')
                .fontSize(F.body)
                .fontColor(C.TextMuted)
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)

        PlayBar({
          onOpenPlayer: () => {
            this.showPlayer = true;
          },
        })
      }
      .width('100%')
      .height('100%')

      if (this.showPlayer) {
        PlayerScreen({
          onClose: () => {
            this.showPlayer = false;
          },
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C.BgDeep)
  }
}
