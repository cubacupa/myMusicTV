/**
 * 核心模型：平台标识、音质档位、歌曲。
 * 与原 Android 项目 data/model/Source.kt、Track.kt 对齐。
 * key 值必须与 lx-music v4 协议完全一致，否则脚本 musicUrl 请求的 type 对不上。
 */

export enum SourceID {
  KW = 'kw',
  KG = 'kg',
  TX = 'tx',
  WY = 'wy',
  MG = 'mg',
  LOCAL = 'local',
}

const SOURCE_NAMES: Record<string, string> = {
  'kw': '酷我',
  'kg': '酷狗',
  'tx': 'QQ音乐',
  'wy': '网易云',
  'mg': '咪咕',
  'local': '本地',
};

const SOURCE_COLORS: Record<string, string> = {
  'kw': '#F26D4D',
  'kg': '#1AB0F0',
  'tx': '#33CC8C',
  'wy': '#F24552',
  'mg': '#F28A1A',
  'local': '#8E8E93',
};

export function sourceFromKey(key: string | null | undefined): SourceID | null {
  if (!key) {
    return null;
  }
  const all: SourceID[] = [SourceID.KW, SourceID.KG, SourceID.TX, SourceID.WY, SourceID.MG, SourceID.LOCAL];
  for (const s of all) {
    if (s === key) {
      return s;
    }
  }
  return null;
}

export function sourceName(s: SourceID): string {
  return SOURCE_NAMES[s] ?? s;
}

export function sourceColor(s: SourceID): string {
  return SOURCE_COLORS[s] ?? '#8E8E93';
}

/** 可作为在线音乐平台的音源（排除本地） */
export const ONLINE_SOURCES: SourceID[] = [SourceID.KW, SourceID.KG, SourceID.TX, SourceID.WY, SourceID.MG];

/** 发现页固定顺序 */
export const HOME_PAGE_ORDER: SourceID[] = [SourceID.KW, SourceID.WY, SourceID.KG, SourceID.TX];

/**
 * 8 级音质，高 → 低。
 * master > atmos_plus > atmos > hires > flac24bit > flac > 320k > 128k
 */
export enum Quality {
  K128 = '128k',
  K320 = '320k',
  FLAC = 'flac',
  FLAC24 = 'flac24bit',
  HIRES = 'hires',
  ATMOS = 'atmos',
  ATMOS_PLUS = 'atmos_plus',
  MASTER = 'master',
}

export const QUALITY_ORDER: Quality[] = [
  Quality.MASTER,
  Quality.ATMOS_PLUS,
  Quality.ATMOS,
  Quality.HIRES,
  Quality.FLAC24,
  Quality.FLAC,
  Quality.K320,
  Quality.K128,
];

const QUALITY_NAMES: Record<string, string> = {
  '128k': '标准 128k',
  '320k': '高品 320k',
  'flac': '无损 FLAC',
  'flac24bit': 'Hi-Res 24bit',
  'hires': 'Hi-Res 高解析',
  'atmos': '臻品全景声',
  'atmos_plus': '臻品全景声 2.0',
  'master': '臻品母带',
};

const QUALITY_BADGES: Record<string, string> = {
  'master': 'Master',
  'atmos': 'Atmos',
  'atmos_plus': 'Atmos',
  'hires': 'Hi-Res',
  'flac24bit': 'Hi-Res',
  'flac': 'SQ',
  '320k': 'HQ',
  '128k': 'STD',
};

/** 目录元数据几乎不会上报的四个扩展档位，允许在脚本声明支持时跳过 trackQualities 检查 */
const EXTENDED_QUALITIES: string[] = ['hires', 'atmos', 'atmos_plus', 'master'];

export function qualityFromKey(key: string | null | undefined): Quality | null {
  if (!key) {
    return null;
  }
  for (const q of QUALITY_ORDER) {
    if (q === key) {
      return q;
    }
  }
  return null;
}

export function qualityName(q: Quality): string {
  return QUALITY_NAMES[q] ?? q;
}

export function qualityBadge(q: Quality): string {
  return QUALITY_BADGES[q] ?? 'STD';
}

export function qualityColor(q: Quality): string {
  if (q === Quality.MASTER || q === Quality.ATMOS || q === Quality.ATMOS_PLUS || q === Quality.HIRES) {
    return '#D99E21';
  }
  if (q === Quality.FLAC24 || q === Quality.FLAC) {
    return '#664DD9';
  }
  if (q === Quality.K320) {
    return '#1A8C6B';
  }
  return '#8E8E93';
}

export function isExtendedTier(q: Quality): boolean {
  return EXTENDED_QUALITIES.includes(q);
}

/** 数字排名：0 = 最高（master） */
export function qualityRank(q: Quality): number {
  return QUALITY_ORDER.indexOf(q);
}

export function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** 一组可用音质里最高的一档（rank 越小越高） */
export function highestQuality(qs: Quality[]): Quality | null {
  if (qs.length === 0) {
    return null;
  }
  let best: Quality = qs[0];
  for (const q of qs) {
    if (qualityRank(q) < qualityRank(best)) {
      best = q;
    }
  }
  return best;
}

/** 一首可播放的歌。extras 承载脚本 musicInfo 需要的平台专有字段（酷狗 hash、网易 mvId、QQ strMediaMid）。 */
export class Track {
  id: string = '';
  name: string = '';
  singer: string = '';
  albumName: string | null = null;
  albumId: string | null = null;
  source: SourceID = SourceID.KW;
  songmid: string = '';
  duration: number | null = null;
  picURL: string | null = null;
  qualities: Quality[] = [];
  extras: Record<string, string> = {};

  constructor(id: string = '', name: string = '', singer: string = '', source: SourceID = SourceID.KW,
    songmid: string = '') {
    this.id = id;
    this.name = name;
    this.singer = singer;
    this.source = source;
    this.songmid = songmid;
  }

  static makeID(source: SourceID, songmid: string): string {
    return `${source}_${songmid}`;
  }

  get subtitle(): string {
    if (this.albumName && this.albumName.length > 0) {
      return `${this.singer} · ${this.albumName}`;
    }
    return this.singer;
  }

  get intervalText(): string {
    if (this.duration == null || this.duration <= 0) {
      return '';
    }
    const d = this.duration;
    return `${pad2(Math.floor(d / 60))}:${pad2(d % 60)}`;
  }

  get hasMv(): boolean {
    const mv = this.extras['mvId'];
    return mv != null && mv.length > 0;
  }

  toJSON(): TrackJson {
    return {
      id: this.id,
      name: this.name,
      singer: this.singer,
      albumName: this.albumName,
      albumId: this.albumId,
      source: this.source,
      songmid: this.songmid,
      duration: this.duration,
      picURL: this.picURL,
      qualities: this.qualities,
      extras: this.extras,
    };
  }

  static fromJSON(j: TrackJson): Track {
    const t = new Track();
    const src = sourceFromKey(j.source) ?? SourceID.KW;
    t.id = j.id ?? Track.makeID(src, j.songmid ?? '');
    t.name = j.name ?? '';
    t.singer = j.singer ?? '';
    t.albumName = j.albumName ?? null;
    t.albumId = j.albumId ?? null;
    t.source = src;
    t.songmid = j.songmid ?? '';
    t.duration = j.duration ?? null;
    t.picURL = j.picURL ?? null;
    t.qualities = (j.qualities ?? []) as Quality[];
    t.extras = j.extras ?? {};
    return t;
  }
}

export interface TrackJson {
  id?: string;
  name?: string;
  singer?: string;
  albumName?: string | null;
  albumId?: string | null;
  source?: string;
  songmid?: string;
  duration?: number | null;
  picURL?: string | null;
  qualities?: string[];
  extras?: Record<string, string>;
}

/** 已解析出播放地址的歌 */
export class ResolvedTrack {
  url: string = '';
  quality: Quality = Quality.K320;
  /** 实际使用的音源脚本 id，空表示内置直连兜底 */
  scriptId: string = '';
  lyric: string | null = null;
  /** 是否发生了降级（请求档位 ≠ 实际档位） */
  degraded: boolean = false;
  /** 给用户看的降级/换源提示，正常解析为 null */
  warning: string | null = null;
}
