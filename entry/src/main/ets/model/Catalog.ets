import { SourceID, Track } from './Core';

/** 歌单摘要（平台侧 id） */
export class SonglistInfo {
  id: string = '';
  source: SourceID = SourceID.KW;
  name: string = '';
  author: string = '';
  picURL: string | null = null;
  trackCount: number | null = null;
  playCount: string | null = null;

  constructor(id: string = '', source: SourceID = SourceID.KW, name: string = '') {
    this.id = id;
    this.source = source;
    this.name = name;
  }
}

export class SonglistDetail {
  info: SonglistInfo = new SonglistInfo();
  tracks: Track[] = [];

  constructor(info: SonglistInfo = new SonglistInfo(), tracks: Track[] = []) {
    this.info = info;
    this.tracks = tracks;
  }
}

/** 平台排序选项 */
export class SonglistOrder {
  id: string = '';
  name: string = '';

  constructor(id: string = '', name: string = '') {
    this.id = id;
    this.name = name;
  }
}

/** 歌单分类标签，id 为空表示「全部」 */
export class SonglistTag {
  static readonly ALL: SonglistTag = new SonglistTag('', '全部');

  id: string = '';
  name: string = '';

  constructor(id: string = '', name: string = '') {
    this.id = id;
    this.name = name;
  }
}

export class SonglistTagGroup {
  name: string = '';
  tags: SonglistTag[] = [];

  constructor(name: string = '', tags: SonglistTag[] = []) {
    this.name = name;
    this.tags = tags;
  }
}

/** 排行榜条目 */
export class BoardInfo {
  id: string = '';
  source: SourceID = SourceID.KW;
  bangid: string = '';
  name: string = '';
  picURL: string | null = null;

  constructor(id: string = '', source: SourceID = SourceID.KW, bangid: string = '', name: string = '') {
    this.id = id;
    this.source = source;
    this.bangid = bangid;
    this.name = name;
  }
}

export class MvQuality {
  type: string = '';
  url: string | null = null;
  size: string | null = null;
}

/** MV 结果 */
export class MusicVideoInfo {
  id: string | null = null;
  name: string | null = null;
  url: string | null = null;
  pageUrl: string | null = null;
  qualities: MvQuality[] = [];

  bestUrl(): string | null {
    if (this.url && this.url.length > 0) {
      return this.url;
    }
    for (const q of this.qualities) {
      if (q.url && q.url.length > 0) {
        return q.url;
      }
    }
    return null;
  }
}
