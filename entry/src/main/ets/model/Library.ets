import { SourceID, Track, TrackJson } from './Core';

/** 导入来源：平台歌单。platformTrackIds 记录上次导入时平台列表里的歌，便于「更新歌单」区分用户手动加的歌 */
export class PlaylistOrigin {
  source: SourceID = SourceID.KW;
  id: string = '';
  platformTrackIds: string[] | null = null;

  constructor(source: SourceID = SourceID.KW, id: string = '', platformTrackIds: string[] | null = null) {
    this.source = source;
    this.id = id;
    this.platformTrackIds = platformTrackIds;
  }
}

/** 一个歌曲列表。内置列表用固定 id（love / history），自建列表用随机 id */
export class Playlist {
  static readonly LOVE: string = 'love';
  static readonly HISTORY: string = 'history';
  static readonly LOVE_NAME: string = '我喜欢的';
  static readonly HISTORY_NAME: string = '播放历史';

  id: string = '';
  name: string = '';
  tracks: Track[] = [];
  updatedAt: number = 0;
  origin: PlaylistOrigin | null = null;

  constructor(id: string = '', name: string = '') {
    this.id = id;
    this.name = name;
    this.updatedAt = Date.now();
  }

  get count(): number {
    return this.tracks.length;
  }

  static newId(): string {
    return `pl_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
  }

  static love(): Playlist {
    return new Playlist(Playlist.LOVE, Playlist.LOVE_NAME);
  }

  static history(): Playlist {
    return new Playlist(Playlist.HISTORY, Playlist.HISTORY_NAME);
  }
}

export interface PlaylistJson {
  id?: string;
  name?: string;
  tracks?: TrackJson[];
  updatedAt?: number;
  origin?: PlaylistOriginJson | null;
}

export interface PlaylistOriginJson {
  source?: string;
  id?: string;
  platformTrackIds?: string[] | null;
}

export function playlistFromJson(j: PlaylistJson): Playlist {
  const p = new Playlist(j.id ?? Playlist.newId(), j.name ?? '');
  p.updatedAt = j.updatedAt ?? 0;
  p.tracks = (j.tracks ?? []).map((t) => Track.fromJSON(t));
  if (j.origin) {
    p.origin = new PlaylistOrigin(
      (j.origin.source ?? 'kw') as SourceID,
      j.origin.id ?? '',
      j.origin.platformTrackIds ?? null,
    );
  }
  return p;
}
