import { LengthMetrics } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import { C, D, F } from '../../common/Theme';
import { qualityBadge, qualityColor, sourceName, Track } from '../../model/Core';
import { Player, PlayerState, RepeatMode } from '../../playback/Player';
import { LyricParser, LyricLine } from '../../playback/LyricParser';
import { LibraryStore } from '../../services/LibraryStore';
import { GlyphButton, GlyphIcon } from '../components/GlyphButton';
import { Playlist } from '../../model/Library';
import { MvResolver } from '../../source/MvResolver';

/** 全屏播放器：模糊封面底 + 旋转黑胶 + 逐行歌词 + 波形进度 */
@Component
export struct PlayerScreen {
  @State st: PlayerState = new PlayerState();
  @State rotation: number = 0;
  @State lyricSize: number = 26;
  @State isFav: boolean = false;
  @State showListPicker: boolean = false;
  @State showQueue: boolean = false;
  @State pickerLists: Playlist[] = [];
  @State pickerMsg: string = '';
  /** MV：解析中 / 地址 / 无 MV 提示 */
  @State mvLoading: boolean = false;
  @State mvUrl: string = '';
  @State mvMsg: string = '';
  /** MV 控制条：遥控器 OK 键呼出/收起，左右键选择按钮 */
  @State mvControls: boolean = false;
  @State mvCtrlIndex: number = 1;
  private mvCtrlTimer: number = -1;
  private mvStarted: boolean = false;
  private xController: XComponentController = new XComponentController();
  private listener: (s: PlayerState) => void = (s: PlayerState) => {
    const prevTrackId = this.st.currentTrack()?.id;
    this.st = s;
    const t = s.currentTrack();
    this.isFav = t !== null && LibraryStore.isFavorite(t.id);
    // MV 播完 / 被内核切回音频时收起视频层
    if (this.mvStarted && !s.isMv) {
      this.mvStarted = false;
      this.mvUrl = '';
      this.hideMvControls();
    }
    // 切歌后重置，确保第一句歌词能触发滚动
    if (prevTrackId !== (t?.id ?? '')) {
      this.lastLyricIndex = -1;
    }
    // 每次 lyricIndex 变化都触发歌词滚动
    this.syncLyricScroll();
  };
  private libListener: () => void = () => {
    this.pickerLists = LibraryStore.userLists;
  };
  private rotTimer: number = -1;
  private scroller: Scroller = new Scroller();
  private lastLyricIndex: number = -1;
  onClose: () => void = () => {
  };

  aboutToAppear(): void {
    Player.inst.subscribe(this.listener);
    LibraryStore.subscribe(this.libListener);
    this.pickerLists = LibraryStore.userLists;
    this.rotTimer = setInterval(() => {
      if (this.st.isPlaying) {
        this.rotation = this.rotation + 0.9;
      }
    }, 100);
    // 从 MV 列表点进来的：队列已就绪，直接起视频
    if (Player.inst.pendingMvStart) {
      Player.inst.pendingMvStart = false;
      this.startMv(true);
    }
  }

  aboutToDisappear(): void {
    Player.inst.unsubscribe(this.listener);
    LibraryStore.unsubscribe(this.libListener);
    if (this.rotTimer !== -1) {
      clearInterval(this.rotTimer);
      this.rotTimer = -1;
    }
    this.stopMvCtrlTimer();
  }

  private openPicker(): void {
    this.pickerLists = LibraryStore.userLists;
    this.pickerMsg = '';
    this.showListPicker = true;
  }

  private pickPlaylist(pl: Playlist): void {
    const t = this.st.currentTrack();
    if (t === null) {
      return;
    }
    if (pl.tracks.some((tt) => tt.id === t.id)) {
      this.pickerMsg = `「${pl.name}」里已经有这首歌了`;
      setTimeout(() => {
        this.showListPicker = false;
      }, 900);
      return;
    }
    LibraryStore.addToList(pl.id, t);
    this.pickerMsg = `已加入「${pl.name}」`;
    setTimeout(() => {
      this.showListPicker = false;
    }, 700);
  }

  /** 解析当前歌曲的 MV 地址，成功后显示视频层；fallbackToAudio 用于 MV 列表点播失败时接着放音频 */
  private async startMv(fallbackToAudio: boolean = false): Promise<void> {
    const t = this.st.currentTrack();
    if (t === null || this.mvLoading) {
      return;
    }
    this.mvLoading = true;
    this.mvMsg = '';
    const info = await MvResolver.resolve(t);
    this.mvLoading = false;
    if (info === null || info.url.length === 0) {
      this.mvMsg = '暂无可用 MV';
      setTimeout(() => {
        this.mvMsg = '';
      }, 2500);
      if (fallbackToAudio) {
        await Player.inst.playAt(this.st.index);
      }
      return;
    }
    if (this.st.currentTrack()?.id !== t.id) {
      return;
    }
    this.mvUrl = info.url;
    // 等视频层节点完成渲染后再抢焦点，否则焦点会落回页面根节点
    setTimeout(() => {
      this.focusMvLayer();
    }, 300);
  }

  private focusMvLayer(): void {
    try {
      this.getUIContext().getFocusController().requestFocus('mv_layer');
    } catch (e) {
      // 节点还没进入焦点链时忽略
    }
  }

  /** 退出 MV：释放视频源并回到音频原进度 */
  private async closeMv(): Promise<void> {
    this.mvStarted = false;
    this.hideMvControls();
    await Player.inst.exitMv();
    this.mvUrl = '';
  }

  // ── MV 控制条 ─────────────────────────────────────────

  private showMvControls(): void {
    this.mvControls = true;
    this.mvCtrlIndex = 1;
    this.startMvCtrlTimer();
  }

  private hideMvControls(): void {
    if (!this.mvControls) {
      return;
    }
    this.mvControls = false;
    this.stopMvCtrlTimer();
  }

  private startMvCtrlTimer(): void {
    this.stopMvCtrlTimer();
    this.mvCtrlTimer = setTimeout(() => {
      this.mvCtrlTimer = -1;
      this.hideMvControls();
    }, 8000);
  }

  private stopMvCtrlTimer(): void {
    if (this.mvCtrlTimer !== -1) {
      clearTimeout(this.mvCtrlTimer);
      this.mvCtrlTimer = -1;
    }
  }

  /** 0 快退 / 1 播放暂停 / 2 快进 / 3 退出 MV */
  private onMvAction(index: number): void {
    if (index === 0) {
      Player.inst.seek(Math.max(0, this.st.positionMs - 10000));
    } else if (index === 1) {
      Player.inst.toggle();
    } else if (index === 2) {
      Player.inst.seek(this.st.positionMs + 10000);
    } else {
      this.closeMv();
      return;
    }
    this.startMvCtrlTimer();
  }

  /**
   * MV 视频层按键：
   * OK 呼出控制条 / 确认当前选项；← → 在控制条选项间移动（收起时直接快退/快进）。
   */
  private handleMvKey(e: KeyEvent): void {
    if (e.type !== KeyType.Down) {
      return;
    }
    const isOk = e.keyCode === KeyCode.KEYCODE_DPAD_CENTER
      || e.keyCode === KeyCode.KEYCODE_ENTER
      || e.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER;
    const isLeft = e.keyCode === KeyCode.KEYCODE_DPAD_LEFT;
    const isRight = e.keyCode === KeyCode.KEYCODE_DPAD_RIGHT;
    if (isOk) {
      if (this.mvControls) {
        this.onMvAction(this.mvCtrlIndex);
      } else {
        this.showMvControls();
      }
      return;
    }
    if (!this.mvControls) {
      if (isLeft) {
        Player.inst.seek(Math.max(0, this.st.positionMs - 10000));
      } else if (isRight) {
        Player.inst.seek(this.st.positionMs + 10000);
      }
      return;
    }
    if (isLeft) {
      this.mvCtrlIndex = Math.max(0, this.mvCtrlIndex - 1);
      this.startMvCtrlTimer();
    } else if (isRight) {
      this.mvCtrlIndex = Math.min(3, this.mvCtrlIndex + 1);
      this.startMvCtrlTimer();
    }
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

  private cover(): string {
    const t = this.st.currentTrack();
    if (t === null || t.picURL === null || t.picURL.length === 0) {
      return '';
    }
    return t.picURL;
  }

  private syncLyricScroll(): void {
    if (this.st.lyricIndex === this.lastLyricIndex) {
      return;
    }
    this.lastLyricIndex = this.st.lyricIndex;
    if (this.st.lyricIndex >= 0) {
      try {
        this.scroller.scrollToIndex(this.st.lyricIndex, true, ScrollAlign.CENTER);
      } catch (e) {
        // 滚动失败忽略
      }
    }
  }

  /** 循环按钮：只有 列表循环 / 单曲循环 两态 */
  private repeatGlyph(): string {
    return this.st.repeatMode === RepeatMode.ONE ? '↻¹' : '↻';
  }

  private repeatLabel(): string {
    return this.st.repeatMode === RepeatMode.ONE ? '单曲循环' : '列表循环';
  }

  build() {
    Stack() {
      // 背景：封面放大模糊
      if (this.cover().length > 0) {
        Image(this.cover())
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(60)
          .opacity(0.35)
      }
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#CC0A0D14')

      Column() {
        // 顶栏
        Row() {
          GlyphButton({
            glyph: '×',
            glyphSize: 22,
            onPick: () => {
              if (this.st.isMv) {
                this.closeMv();
              } else {
                this.onClose();
              }
            },
          })
          Blank()
          if (this.st.quality !== null) {
            Text(qualityBadge(this.st.quality!))
              .fontSize(12)
              .fontColor(qualityColor(this.st.quality!))
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(4)
              .borderWidth(1)
              .borderColor(qualityColor(this.st.quality!))
              .margin({ right: D.s })
          }
          Text(this.st.currentTrack() === null ? '' : sourceName(this.st.currentTrack()!.source))
            .fontSize(F.caption)
            .fontColor(C.TextMuted)
        }
        .width('100%')
        .padding({ left: D.xxl, right: D.xxl, top: D.l })

        Row({ space: D.xxl }) {
          // 左：黑胶 + 标题
          Column({ space: D.l }) {
            Stack() {
              Column()
                .width(300)
                .height(300)
                .borderRadius(150)
                .backgroundColor('#121216')
                .borderWidth(2)
                .borderColor('#1F1F26')
              if (this.cover().length > 0) {
                Image(this.cover())
                  .width(190)
                  .height(190)
                  .borderRadius(95)
                  .objectFit(ImageFit.Cover)
              } else {
                Column()
                  .width(190)
                  .height(190)
                  .borderRadius(95)
                  .backgroundColor(C.Card)
              }
              Column()
                .width(16)
                .height(16)
                .borderRadius(8)
                .backgroundColor(C.BgDeep)
            }
            .width(300)
            .height(300)
            .rotate({ angle: this.rotation })

            Column({ space: 6 }) {
              Text(this.st.currentTrack() === null ? '未播放' : this.st.currentTrack()!.name)
                .fontSize(28)
                .fontWeight(FontWeight.Bold)
                .fontColor(C.TextPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.st.currentTrack() === null ? '' : this.st.currentTrack()!.singer)
                .fontSize(F.bodyLarge)
                .fontColor(C.TextSecondary)
                .maxLines(1)
              if (this.st.warning !== null) {
                Text(this.st.warning!)
                  .fontSize(F.caption)
                  .fontColor(C.Warning)
                  .maxLines(2)
              }
              if (this.st.error !== null) {
                Text(this.st.error!)
                  .fontSize(F.caption)
                  .fontColor(C.Danger)
                  .maxLines(2)
              }
              if (this.mvMsg.length > 0) {
                Text(this.mvMsg)
                  .fontSize(F.caption)
                  .fontColor(C.TextMuted)
              }
            }
            .width(340)
            .alignItems(HorizontalAlign.Center)
          }
          .width(380)

          // 右：歌词
          Column() {
            List({ scroller: this.scroller }) {
              ForEach(this.st.lyrics, (line: LyricLine, idx: number) => {
                ListItem() {
                  Column({ space: 2 }) {
                    Text(line.text.length > 0 ? line.text : ' ')
                      .fontSize(this.lyricSize)
                      .fontWeight(idx === this.st.lyricIndex ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(idx === this.st.lyricIndex ? C.LyricActive : C.LyricIdle)
                      .textAlign(TextAlign.Center)
                      .width('100%')
                      .opacity(idx === this.st.lyricIndex ? 1 : 0.55)
                    if (line.translation !== null && line.translation.length > 0) {
                      Text(line.translation)
                        .fontSize(this.lyricSize * 0.62)
                        .fontColor(idx === this.st.lyricIndex ? C.TextSecondary : C.TextMuted)
                        .textAlign(TextAlign.Center)
                        .width('100%')
                    }
                  }
                  .padding({ top: 10, bottom: 10 })
                  .width('100%')
                }
              }, (line: LyricLine) => `${line.id}`)
            }
            .width('100%')
            .height('100%')
            .scrollBar(BarState.Off)
            .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(80) })
          }
          .layoutWeight(1)
          .height(420)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: D.xxl, right: D.xxl })
        .alignItems(VerticalAlign.Center)

        // 进度 + 控制
        Column({ space: D.m }) {
          Row({ space: D.m }) {
            Text(this.fmt(this.st.positionMs))
              .fontSize(F.caption)
              .fontColor(C.TextMuted)
              .width(52)
            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width('100%')
                .height(4)
                .borderRadius(2)
                .backgroundColor('#33FFFFFF')
              Row()
                .width(`${this.progressRatio() * 100}%`)
                .height(4)
                .borderRadius(2)
                .backgroundColor(C.Progress)
            }
            .layoutWeight(1)
            .height(4)
            Text(this.fmt(this.st.durationMs))
              .fontSize(F.caption)
              .fontColor(C.TextMuted)
              .width(52)
              .textAlign(TextAlign.End)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: D.l }) {
            GlyphButton({
              glyph: this.isFav ? '♥' : '♡',
              glyphSize: 14,
              danger: this.isFav,
              onPick: () => {
                const t = this.st.currentTrack();
                if (t !== null) {
                  LibraryStore.toggleFavorite(t);
                  this.isFav = LibraryStore.isFavorite(t.id);
                }
              },
            })
            GlyphButton({
              glyph: '+',
              glyphSize: 26,
              onPick: () => {
                this.openPicker();
              },
            })
            GlyphButton({
              glyph: this.repeatGlyph(),
              glyphSize: 22,
              onPick: () => {
                Player.inst.setRepeatMode(this.st.repeatMode === RepeatMode.ONE
                  ? RepeatMode.ALL : RepeatMode.ONE);
              },
            })
            GlyphButton({
              icon: GlyphIcon.PREV,
              iconSize: 20,
              onPick: () => {
                Player.inst.prev();
              },
            })
            GlyphButton({
              icon: this.st.isPlaying ? GlyphIcon.PAUSE : GlyphIcon.PLAY,
              iconSize: 26,
              accent: true,
              onPick: () => {
                Player.inst.toggle();
              },
            })
            GlyphButton({
              icon: GlyphIcon.NEXT,
              iconSize: 20,
              onPick: () => {
                Player.inst.next();
              },
            })
            GlyphButton({
              glyph: this.st.shuffle ? '⇄' : '→',
              glyphSize: 22,
              onPick: () => {
                Player.inst.toggleShuffle();
              },
            })
            GlyphButton({
              glyph: 'A',
              glyphSize: this.lyricSize - 6,
              onPick: () => {
                if (this.lyricSize <= 22) {
                  this.lyricSize = 26;
                } else if (this.lyricSize < 32) {
                  this.lyricSize = 32;
                } else {
                  this.lyricSize = 22;
                }
              },
            })
            if (this.st.currentTrack() !== null && this.st.currentTrack()!.hasMv) {
              GlyphButton({
                glyph: this.mvLoading ? '…' : 'MV',
                glyphSize: 13,
                onPick: () => {
                  this.startMv();
                },
              })
            }
            GlyphButton({
              icon: GlyphIcon.QUEUE,
              iconSize: 20,
              onPick: () => {
                this.showListPicker = false;
                this.showQueue = true;
              },
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)

          Text(`${this.st.shuffle ? '随机播放' : '顺序播放'} · ${this.repeatLabel()}`)
            .fontSize(10)
            .fontColor(C.TextMuted)
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ left: D.xxl, right: D.xxl, bottom: D.xl })
      }
      .width('100%')
      .height('100%')

      // 播放列表浮层：点任意一首直接跳过去
      if (this.showQueue) {
        Column() {
          Blank()
          Column({ space: D.m }) {
            Row({ space: D.m }) {
              Text('播放列表')
                .fontSize(F.bodyLarge)
                .fontWeight(FontWeight.Medium)
                .fontColor(C.TextPrimary)
              Text(`${this.st.queue.length} 首`)
                .fontSize(F.caption)
                .fontColor(C.TextMuted)
              Blank()
              Text('关闭')
                .fontSize(F.caption)
                .fontColor(C.TextSecondary)
                .padding({ left: D.m, right: D.m, top: 6, bottom: 6 })
                .borderRadius(D.radiusSmall)
                .backgroundColor(C.Card)
                .focusable(true)
                .onClick(() => {
                  this.showQueue = false;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            List({ space: 2 }) {
              ForEach(this.st.queue, (t: Track, i: number) => {
                ListItem() {
                  Row({ space: D.m }) {
                    Text(`${i + 1}`)
                      .fontSize(F.caption)
                      .fontColor(i === this.st.index ? C.BrandPrimary : C.TextMuted)
                      .width(32)
                    Column({ space: 2 }) {
                      Text(t.name)
                        .fontSize(F.body)
                        .fontColor(i === this.st.index ? C.BrandPrimary : C.TextPrimary)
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
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    if (i === this.st.index) {
                      Text('正在播放')
                        .fontSize(10)
                        .fontColor(C.BrandBright)
                    }
                  }
                  .width('100%')
                  .padding({ left: D.m, right: D.m, top: 8, bottom: 8 })
                  .borderRadius(D.radiusSmall)
                  .backgroundColor(i === this.st.index ? C.CardElevated : '#00000000')
                  .focusable(true)
                  .onClick(() => {
                    Player.inst.playAt(i);
                    this.showQueue = false;
                  })
                }
              }, (t: Track, i: number) => `q_${i}_${t.id}`)
            }
            .width('100%')
            .layoutWeight(1)
            .scrollBar(BarState.Auto)
          }
          .width(720)
          .height('70%')
          .padding(D.l)
          .borderRadius(D.radiusLarge)
          .backgroundColor(C.BgDeep)
          .borderWidth(1)
          .borderColor(C.CardElevated)
          Blank()
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#99000000')
        .onClick(() => {
          this.showQueue = false;
        })
      }

      // 加入歌单选择器覆盖层
      if (this.showListPicker) {
        Column() {
          Blank()
          Column({ space: D.m }) {
            Text('加入自建歌单')
              .fontSize(F.bodyLarge)
              .fontWeight(FontWeight.Medium)
              .fontColor(C.TextPrimary)
              .width('100%')

            if (this.pickerMsg.length > 0) {
              Text(this.pickerMsg)
                .fontSize(F.body)
                .fontColor(C.BrandBright)
                .width('100%')
            } else if (this.pickerLists.length === 0) {
              Column({ space: D.s }) {
                Text('还没有自建歌单')
                  .fontSize(F.body)
                  .fontColor(C.TextSecondary)
                Text('去「我的」页建一个吧')
                  .fontSize(F.caption)
                  .fontColor(C.TextMuted)
              }
              .width('100%')
              .padding(D.xl)
              .alignItems(HorizontalAlign.Center)
            } else {
              ForEach(this.pickerLists, (pl: Playlist) => {
                Row({ space: D.m }) {
                  Column({ space: 2 }) {
                    Text(pl.name)
                      .fontSize(F.body)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(C.TextPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(`${pl.tracks.length} 首`)
                      .fontSize(F.caption)
                      .fontColor(C.TextMuted)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (pl.tracks.some((tt) => {
                    const t = this.st.currentTrack();
                    return t !== null && tt.id === t.id;
                  })) {
                    Text('已在里面')
                      .fontSize(F.caption)
                      .fontColor(C.TextMuted)
                  }
                }
                .width('100%')
                .padding({ left: D.l, right: D.l, top: D.m, bottom: D.m })
                .borderRadius(D.radiusMedium)
                .backgroundColor(C.Card)
                .focusable(true)
                .onClick(() => {
                  this.pickPlaylist(pl);
                })
              }, (pl: Playlist) => pl.id)
            }

            Row() {
              Text('取消')
                .fontSize(F.caption)
                .fontColor(C.TextSecondary)
                .padding({ left: D.l, right: D.l, top: D.m, bottom: D.m })
                .borderRadius(D.radiusMedium)
                .backgroundColor(C.Card)
                .focusable(true)
                .onClick(() => {
                  this.showListPicker = false;
                })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
          }
          .width(520)
          .padding(D.l)
          .borderRadius(D.radiusLarge)
          .backgroundColor(C.BgDeep)
          .borderWidth(1)
          .borderColor(C.CardElevated)
          Blank()
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#99000000')
        .onClick(() => {
          this.showListPicker = false;
        })
      }

      // MV 视频层：同一个 AVPlayer 输出到 XComponent 的 surface
      if (this.mvUrl.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          XComponent({ id: 'mv_surface', type: XComponentType.SURFACE, controller: this.xController })
            .width('100%')
            .height('100%')
            .onLoad(() => {
              const sid = this.xController.getXComponentSurfaceId();
              if (!this.mvStarted && sid.length > 0) {
                this.mvStarted = true;
                Player.inst.playMvUrl(this.mvUrl, sid);
                try {
                  this.getUIContext().getFocusController().requestFocus('mv_layer');
                } catch (e) {
                  // 焦点切换失败时遥控器可能落到下层按钮
                }
              }
            })

          // 透明按键层：承接遥控器 OK / 左右键（Text 聚焦不显示焦点框）
          Text(' ')
            .width('100%')
            .height('100%')
            .fontSize(1)
            .fontColor('#00000000')
            .backgroundColor('#00000000')
            .focusable(true)
            .id('mv_layer')
            .defaultFocus(true)
            .onKeyEvent((e: KeyEvent) => {
              this.handleMvKey(e);
            })
            .onClick(() => {
              // 灵犀遥控是指针式：点画面呼出/收起控制条
              if (this.mvControls) {
                this.hideMvControls();
              } else {
                this.showMvControls();
              }
            })

          Row({ space: D.m }) {
            GlyphButton({
              glyph: '×',
              glyphSize: 22,
              onPick: () => {
                this.closeMv();
              },
            })
            Blank()
            Column({ space: 2 }) {
              Text(this.st.currentTrack() === null ? '' : this.st.currentTrack()!.name)
                .fontSize(F.bodyLarge)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.st.currentTrack() === null ? '' : this.st.currentTrack()!.singer)
                .fontSize(F.caption)
                .fontColor('#B3FFFFFF')
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Center)
            Blank()
            Text('MV')
              .fontSize(11)
              .fontColor('#FFFFFF')
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(4)
              .borderWidth(1)
              .borderColor('#66FFFFFF')
          }
          .width('100%')
          .padding({ left: D.xxl, right: D.xxl, top: D.l })
          .alignItems(VerticalAlign.Center)

          // 控制条：遥控器 OK 呼出，5 秒无操作自动收起
          if (this.mvControls) {
            Column() {
              Blank()
              Column({ space: D.m }) {
                Row({ space: D.m }) {
                  Text(this.fmt(this.st.positionMs))
                    .fontSize(F.caption)
                    .fontColor('#FFFFFF')
                    .width(52)
                  Stack({ alignContent: Alignment.Start }) {
                    Row()
                      .width('100%')
                      .height(4)
                      .borderRadius(2)
                      .backgroundColor('#66FFFFFF')
                    Row()
                      .width(`${this.progressRatio() * 100}%`)
                      .height(4)
                      .borderRadius(2)
                      .backgroundColor(C.Progress)
                  }
                  .layoutWeight(1)
                  .height(4)
                  Text(this.fmt(this.st.durationMs))
                    .fontSize(F.caption)
                    .fontColor('#FFFFFF')
                    .width(52)
                    .textAlign(TextAlign.End)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: D.l }) {
                  Button('-10秒')
                    .fontSize(15)
                    .fontColor(C.TextPrimary)
                    .width(96)
                    .height(64)
                    .borderRadius(32)
                    .backgroundColor('#CC2A2D38')
                    .borderWidth(this.mvCtrlIndex === 0 ? 3 : 0)
                    .borderColor(C.FocusBorder)
                    .focusable(false)
                    .onClick(() => {
                      this.onMvAction(0);
                    })
                  Button(this.st.isPlaying ? '暂停' : '播放')
                    .fontSize(18)
                    .fontColor(C.BgDeep)
                    .width(88)
                    .height(72)
                    .borderRadius(36)
                    .backgroundColor(C.BrandPrimary)
                    .borderWidth(this.mvCtrlIndex === 1 ? 3 : 0)
                    .borderColor('#FFFFFF')
                    .focusable(false)
                    .onClick(() => {
                      this.onMvAction(1);
                    })
                  Button('+10秒')
                    .fontSize(15)
                    .fontColor(C.TextPrimary)
                    .width(96)
                    .height(64)
                    .borderRadius(32)
                    .backgroundColor('#CC2A2D38')
                    .borderWidth(this.mvCtrlIndex === 2 ? 3 : 0)
                    .borderColor(C.FocusBorder)
                    .focusable(false)
                    .onClick(() => {
                      this.onMvAction(2);
                    })
                  Button('退出MV')
                    .fontSize(15)
                    .fontColor(C.TextPrimary)
                    .width(104)
                    .height(64)
                    .borderRadius(32)
                    .backgroundColor('#CC2A2D38')
                    .borderWidth(this.mvCtrlIndex === 3 ? 3 : 0)
                    .borderColor(C.FocusBorder)
                    .focusable(false)
                    .onClick(() => {
                      this.onMvAction(3);
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)

                Text('点击按钮操作 · 点画面收起')
                  .fontSize(11)
                  .fontColor('#99FFFFFF')
                  .width('100%')
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .padding({ left: D.xxl, right: D.xxl, top: D.l, bottom: D.xl })
              .backgroundColor('#B3000000')
              .onClick(() => {
                // 点击控制条空白处不穿透到视频层，避免误收起
              })
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.End)
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Black)
      }
    }
    .width('100%')
    .height('100%')
  }
}
