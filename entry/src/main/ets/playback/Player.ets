import { media } from '@kit.MediaKit';
import { avSession } from '@kit.AVSessionKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Quality, ResolvedTrack, Track, qualityName } from '../model/Core';
import { SourceManager } from '../source/SourceManager';
import { LyricLine, LyricParser } from './LyricParser';
import { LyricsFetcher } from './LyricsFetcher';

const DOMAIN: number = 0x0001;
const TAG: string = 'WalkmanPlayer';

export enum RepeatMode {
  OFF = 'off',
  ALL = 'all',
  ONE = 'one',
}

/** 播放器对外快照，UI 只读 */
export class PlayerState {
  queue: Track[] = [];
  index: number = -1;
  isPlaying: boolean = false;
  positionMs: number = 0;
  durationMs: number = 0;
  resolving: boolean = false;
  warning: string | null = null;
  quality: Quality | null = null;
  error: string | null = null;
  repeatMode: RepeatMode = RepeatMode.ALL;
  shuffle: boolean = false;
  lyrics: LyricLine[] = [];
  lyricIndex: number = -1;
  buffering: boolean = false;
  /** 当前是否在播放 MV（视频层） */
  isMv: boolean = false;

  currentTrack(): Track | null {
    if (this.index < 0 || this.index >= this.queue.length) {
      return null;
    }
    return this.queue[this.index];
  }

  clone(): PlayerState {
    const s = new PlayerState();
    s.queue = this.queue;
    s.index = this.index;
    s.isPlaying = this.isPlaying;
    s.positionMs = this.positionMs;
    s.durationMs = this.durationMs;
    s.resolving = this.resolving;
    s.warning = this.warning;
    s.quality = this.quality;
    s.error = this.error;
    s.repeatMode = this.repeatMode;
    s.shuffle = this.shuffle;
    s.lyrics = this.lyrics;
    s.lyricIndex = this.lyricIndex;
    s.buffering = this.buffering;
    s.isMv = this.isMv;
    return s;
  }
}

export type StateListener = (s: PlayerState) => void;

/**
 * 播放内核（对应原项目 PlaybackController，用 AVPlayer 替换 ExoPlayer）。
 * 单例；切歌时惰性解析播放地址（平台地址会过期），并拉取歌词。
 */
export class Player {
  private static instance: Player | null = null;

  static get inst(): Player {
    if (Player.instance === null) {
      Player.instance = new Player();
    }
    return Player.instance;
  }

  /** 全局目标音质上限，由设置页写入 */
  targetQuality: Quality = Quality.FLAC24;

  private av: media.AVPlayer | null = null;
  private session: avSession.AVSession | null = null;
  private ctx: common.UIAbilityContext | null = null;
  private state: PlayerState = new PlayerState();
  private listeners: StateListener[] = [];
  private tickTimer: number = -1;
  private prepared: boolean = false;
  private pendingPlay: boolean = false;
  /** 进入 MV 时待绑定的视频 surfaceId，在 initialized 状态设置 */
  private pendingSurfaceId: string = '';
  /** 退出 MV 回到音频时待恢复的进度 */
  private pendingSeekMs: number = 0;
  /** 进入 MV 前的音频进度 */
  private mvReturnMs: number = 0;
  private consecutiveFailures: number = 0;
  private playSeq: number = 0;
  /** 播放历史回调，由外部注入（写入 LibraryStore） */
  historySink: ((t: Track) => void) | null = null;
  /**
   * 输出增益（响度归一）：各平台音源母带响度差异很大，无损源普遍偏响，
   * AVPlayer 默认 1.0 会让同一电视音量档位下比其他播放器响一截。
   * 这里统一压到 60%，使音量档位和其他播放软件接近。
   */
  private outputGain: number = 0.6;

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.av !== null) {
      return;
    }
    this.ctx = context;
    try {
      this.av = await media.createAVPlayer();
      this.bindEvents(this.av);
      await this.setupSession(context);
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'init failed: %{public}s', err.message);
    }
  }

  private async setupSession(context: common.UIAbilityContext): Promise<void> {
    try {
      const s = await avSession.createAVSession(context, 'walkman_tv', 'audio');
      s.on('play', () => {
        this.resume();
      });
      s.on('pause', () => {
        this.pause();
      });
      s.on('playNext', () => {
        this.next();
      });
      s.on('playPrevious', () => {
        this.prev();
      });
      s.on('seek', (timeMs: number) => {
        this.seek(timeMs);
      });
      s.on('stop', () => {
        this.pause();
      });
      await s.activate();
      this.session = s;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'avsession unavailable: %{public}s', err.message);
    }
  }

  private bindEvents(p: media.AVPlayer): void {
    p.on('stateChange', (st: media.AVPlayerState) => {
      hilog.info(DOMAIN, TAG, 'state=%{public}s', st);
      if (st === 'initialized') {
        if (this.pendingSurfaceId.length > 0) {
          try {
            p.surfaceId = this.pendingSurfaceId;
          } catch (e) {
            // surface 绑定失败时 MV 会黑屏，音频不受影响
          }
          this.pendingSurfaceId = '';
        }
        p.prepare().catch((e: BusinessError) => {
          this.onPlayerError(`prepare 失败: ${e.message}`);
        });
      } else if (st === 'prepared') {
        this.prepared = true;
        this.state.durationMs = p.duration;
        this.state.resolving = false;
        try {
          p.setVolume(this.outputGain);
        } catch (e) {
          // 设置音量失败不影响播放
        }
        this.emit();
        if (this.pendingPlay) {
          this.pendingPlay = false;
          p.play().catch((e: BusinessError) => {
            this.onPlayerError(`播放失败: ${e.message}`);
          });
        }
        if (this.pendingSeekMs > 0) {
          const ms = this.pendingSeekMs;
          this.pendingSeekMs = 0;
          try {
            p.seek(ms, media.SeekMode.SEEK_CLOSEST);
          } catch (e) {
            // 恢复进度失败不影响播放
          }
        }
      } else if (st === 'playing') {
        this.state.isPlaying = true;
        this.state.buffering = false;
        this.consecutiveFailures = 0;
        this.startTick();
        this.emit();
        this.updateSessionPlayback();
      } else if (st === 'paused') {
        this.state.isPlaying = false;
        this.stopTick();
        this.emit();
        this.updateSessionPlayback();
      } else if (st === 'completed') {
        this.state.isPlaying = false;
        this.stopTick();
        this.emit();
        this.handleCompleted();
      } else if (st === 'error') {
        this.onPlayerError('播放器进入错误状态');
      } else if (st === 'idle') {
        this.prepared = false;
        this.state.isPlaying = false;
        this.stopTick();
      }
    });
    p.on('durationUpdate', (d: number) => {
      if (d > 0) {
        this.state.durationMs = d;
        this.emit();
      }
    });
    p.on('bufferingUpdate', (info: media.BufferingInfoType, value: number) => {
      if (info === media.BufferingInfoType.BUFFERING_START) {
        this.state.buffering = true;
        this.emit();
      } else if (info === media.BufferingInfoType.BUFFERING_END) {
        this.state.buffering = false;
        this.emit();
      }
    });
    p.on('error', (e: BusinessError) => {
      this.onPlayerError(`播放错误 ${e.code}: ${e.message}`);
    });
  }

  private tick(): void {
    const p = this.av;
    if (p === null) {
      return;
    }
    const pos = p.currentTime;
    if (pos >= 0) {
      this.state.positionMs = pos;
      if (this.state.durationMs <= 0 && p.duration > 0) {
        this.state.durationMs = p.duration;
      }
      const idx = LyricParser.activeIndex(pos / 1000, this.state.lyrics);
      if (idx !== this.state.lyricIndex) {
        this.state.lyricIndex = idx;
      }
      this.emit();
    }
  }

  private startTick(): void {
    if (this.tickTimer !== -1) {
      return;
    }
    this.tickTimer = setInterval(() => {
      this.tick();
    }, 300);
  }

  private stopTick(): void {
    if (this.tickTimer !== -1) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  subscribe(cb: StateListener): void {
    if (!this.listeners.includes(cb)) {
      this.listeners.push(cb);
    }
    cb(this.state.clone());
  }

  unsubscribe(cb: StateListener): void {
    const i = this.listeners.indexOf(cb);
    if (i >= 0) {
      this.listeners.splice(i, 1);
    }
  }

  snapshot(): PlayerState {
    return this.state.clone();
  }

  private emit(): void {
    const snap = this.state.clone();
    for (const cb of this.listeners) {
      cb(snap);
    }
  }

  // ── 队列控制 ─────────────────────────────────────────────

  async playQueue(tracks: Track[], startIndex: number): Promise<void> {
    this.state.queue = tracks;
    this.state.index = -1;
    this.consecutiveFailures = 0;
    await this.playAt(startIndex);
  }

  /** MV 列表点播：PlayerScreen 挂载后直接起视频，不需要先解析音频 */
  pendingMvStart: boolean = false;

  /** 只建立队列上下文不解析音频；退出 MV 时再按队列播音频 */
  setQueueForMv(tracks: Track[], index: number): void {
    this.playSeq++;
    this.state.queue = tracks;
    this.state.index = index;
    this.state.isPlaying = false;
    this.state.positionMs = 0;
    this.state.durationMs = 0;
    this.state.resolving = false;
    this.state.warning = null;
    this.state.quality = null;
    this.state.error = null;
    this.state.lyrics = [];
    this.state.lyricIndex = -1;
    this.state.isMv = false;
    this.pendingMvStart = true;
    this.emit();
  }

  async playAt(index: number): Promise<void> {
    if (index < 0 || index >= this.state.queue.length) {
      return;
    }
    const track = this.state.queue[index];
    const seq = ++this.playSeq;
    this.state.index = index;
    this.state.resolving = true;
    this.state.warning = null;
    this.state.error = null;
    this.state.positionMs = 0;
    this.state.durationMs = 0;
    this.state.lyrics = [];
    this.state.lyricIndex = -1;
    this.state.quality = null;
    this.state.isMv = false;
    this.emit();

    let resolved: ResolvedTrack | null = null;
    try {
      resolved = await SourceManager.resolveMusicURL(track, this.targetQuality);
    } catch (e) {
      const err = e as Error;
      if (seq !== this.playSeq) {
        return;
      }
      this.state.resolving = false;
      this.state.error = err.message;
      this.emit();
      await this.skipAfterFailure();
      return;
    }
    if (seq !== this.playSeq) {
      return;
    }

    this.state.warning = resolved.warning;
    this.state.quality = resolved.quality;
    this.emit();

    if (this.historySink !== null) {
      this.historySink(track);
    }
    this.loadLyrics(track);
    this.updateSessionMetadata(track);

    await this.playUrl(resolved.url);
  }

  private async playUrl(url: string): Promise<void> {
    const p = this.av;
    if (p === null) {
      return;
    }
    try {
      if (p.state !== 'idle') {
        await p.reset();
      }
      this.prepared = false;
      this.pendingPlay = true;
      p.url = url;
    } catch (e) {
      const err = e as BusinessError;
      this.onPlayerError(`设置播放地址失败: ${err.message}`);
    }
  }

  private async skipAfterFailure(): Promise<void> {
    this.consecutiveFailures++;
    if (this.consecutiveFailures >= 3) {
      this.consecutiveFailures = 0;
      this.emit();
      return;
    }
    if (this.state.index + 1 < this.state.queue.length) {
      await this.playAt(this.state.index + 1);
    }
  }

  private onPlayerError(message: string): void {
    hilog.error(DOMAIN, TAG, '%{public}s', message);
    this.state.resolving = false;
    this.state.isPlaying = false;
    this.state.error = message;
    this.stopTick();
    this.emit();
  }

  // ── MV ───────────────────────────────────────────────

  /**
   * 用同一个 AVPlayer 播放 MV：绑定 XComponent 的 surfaceId 后换成视频媒体源。
   * surfaceId 必须在 initialized 状态设置，所以先记下来，在 stateChange 里绑定。
   */
  async playMvUrl(url: string, surfaceId: string): Promise<void> {
    const p = this.av;
    if (p === null) {
      return;
    }
    this.mvReturnMs = this.state.positionMs;
    this.state.isMv = true;
    this.state.resolving = true;
    this.state.error = null;
    this.state.warning = null;
    this.emit();
    try {
      if (p.state !== 'idle') {
        await p.reset();
      }
      this.pendingSurfaceId = surfaceId;
      this.pendingSeekMs = 0;
      this.prepared = false;
      this.pendingPlay = true;
      p.url = url;
    } catch (e) {
      const err = e as BusinessError;
      this.state.isMv = false;
      this.onPlayerError(`MV 播放失败: ${err.message}`);
    }
  }

  /** 退出 MV：释放视频源，回到当前歌曲音频并恢复原进度 */
  async exitMv(): Promise<void> {
    if (!this.state.isMv) {
      return;
    }
    const idx = this.state.index;
    const pos = this.mvReturnMs;
    this.state.isMv = false;
    const p = this.av;
    if (p !== null) {
      try {
        if (p.state !== 'idle') {
          await p.reset();
        }
      } catch (e) {
        // 重置失败交给后续 playAt 覆盖
      }
    }
    this.emit();
    if (idx >= 0 && idx < this.state.queue.length) {
      await this.playAt(idx);
      if (pos > 1000) {
        this.pendingSeekMs = pos;
      }
    }
  }

  async toggle(): Promise<void> {
    if (this.state.isPlaying) {
      await this.pause();
    } else {
      await this.resume();
    }
  }

  async resume(): Promise<void> {
    const p = this.av;
    if (p === null) {
      return;
    }
    try {
      if (p.state === 'prepared' || p.state === 'paused' || p.state === 'completed') {
        await p.play();
      }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'resume failed: %{public}s', err.message);
    }
  }

  async pause(): Promise<void> {
    const p = this.av;
    if (p === null) {
      return;
    }
    try {
      if (p.state === 'playing') {
        await p.pause();
      }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'pause failed: %{public}s', err.message);
    }
  }

  async next(): Promise<void> {
    if (this.state.queue.length === 0) {
      return;
    }
    let nextIdx = this.state.index + 1;
    if (this.state.shuffle) {
      nextIdx = Math.floor(Math.random() * this.state.queue.length);
    } else if (nextIdx >= this.state.queue.length) {
      if (this.state.repeatMode === RepeatMode.OFF) {
        await this.pause();
        return;
      }
      nextIdx = 0;
    }
    await this.playAt(nextIdx);
  }

  async prev(): Promise<void> {
    if (this.state.queue.length === 0) {
      return;
    }
    let prevIdx = this.state.index - 1;
    if (prevIdx < 0) {
      prevIdx = this.state.queue.length - 1;
    }
    await this.playAt(prevIdx);
  }

  async seek(ms: number): Promise<void> {
    const p = this.av;
    if (p === null) {
      return;
    }
    try {
      if (p.state === 'playing' || p.state === 'paused' || p.state === 'prepared') {
        await p.seek(Math.max(0, Math.floor(ms)), media.SeekMode.SEEK_CLOSEST);
        this.state.positionMs = ms;
        this.emit();
      }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'seek failed: %{public}s', err.message);
    }
  }

  private async handleCompleted(): Promise<void> {
    if (this.state.isMv) {
      // MV 放完回到音频队列
      this.state.isMv = false;
      this.emit();
    }
    if (this.state.repeatMode === RepeatMode.ONE) {
      await this.seek(0);
      await this.resume();
      return;
    }
    if (this.state.repeatMode === RepeatMode.OFF && this.state.index >= this.state.queue.length - 1) {
      return;
    }
    await this.next();
  }

  setRepeatMode(mode: RepeatMode): void {
    this.state.repeatMode = mode;
    this.emit();
  }

  toggleShuffle(): void {
    this.state.shuffle = !this.state.shuffle;
    this.emit();
  }

  /** 歌词：优先脚本，其次内置直连歌词接口，失败时留空 */
  private async loadLyrics(track: Track): Promise<void> {
    try {
      const raw = await LyricsFetcher.fetch(track);
      if (raw.lyric.length > 0) {
        this.state.lyrics = LyricParser.parse(raw.lyric, raw.translation);
        this.state.lyricIndex = -1;
        this.emit();
      }
    } catch (e) {
      // 歌词失败不影响播放
    }
  }

  private async updateSessionMetadata(track: Track): Promise<void> {
    const s = this.session;
    if (s === null) {
      return;
    }
    try {
      const md: avSession.AVMetadata = {
        assetId: track.id,
        title: track.name,
        artist: track.singer,
        album: track.albumName ?? '',
      };
      if (track.picURL !== null) {
        md.mediaImage = track.picURL;
      }
      await s.setAVMetadata(md);
    } catch (e) {
      // 元数据失败不影响播放
    }
  }

  private async updateSessionPlayback(): Promise<void> {
    const s = this.session;
    if (s === null) {
      return;
    }
    try {
      await s.setAVPlaybackState({
        state: this.state.isPlaying ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: {
          elapsedTime: this.state.positionMs,
          updateTime: Date.now(),
        },
        speed: 1.0,
      });
    } catch (e) {
      // 忽略
    }
  }

  get qualityLabel(): string {
    return this.state.quality === null ? '' : qualityName(this.state.quality);
  }
}
