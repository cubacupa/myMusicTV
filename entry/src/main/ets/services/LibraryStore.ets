import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { Track } from '../model/Core';
import { Playlist, PlaylistJson, PlaylistOriginJson, playlistFromJson } from '../model/Library';

interface LibraryFileJson {
  love?: PlaylistJson;
  history?: PlaylistJson;
  userLists?: PlaylistJson[];
  searchHistory?: string[];
}

function playlistToJson(p: Playlist): PlaylistJson {
  const origin: PlaylistOriginJson | null = p.origin === null ? null : {
    source: p.origin.source,
    id: p.origin.id,
    platformTrackIds: p.origin.platformTrackIds,
  };
  return {
    id: p.id,
    name: p.name,
    updatedAt: p.updatedAt,
    tracks: p.tracks.map((t: Track) => t.toJSON()),
    origin: origin,
  };
}

/**
 * 我的收藏 / 播放历史 / 自建歌单的本地持久化（对应原项目 data/store/LibraryStore.kt）。
 * 存到 filesDir/library.json；UI 通过 subscribe 在数据变更后刷新。
 */
export class LibraryStore {
  private static ctx: common.UIAbilityContext | null = null;
  private static fileText: string = '';

  static love: Playlist = Playlist.love();
  static history: Playlist = Playlist.history();
  static userLists: Playlist[] = [];
  /** 最近搜索关键词，新的在前 */
  static searchHistory: string[] = [];
  private static readonly SEARCH_HISTORY_MAX: number = 12;

  private static listeners: (() => void)[] = [];

  private static filePath(): string {
    const ctx = LibraryStore.ctx;
    return ctx === null ? '' : `${ctx.filesDir}/library.json`;
  }

  /** 同步加载；应在页面构建前调用 */
  static init(ctx: common.UIAbilityContext): void {
    LibraryStore.ctx = ctx;
    LibraryStore.love = Playlist.love();
    LibraryStore.history = Playlist.history();
    LibraryStore.userLists = [];
    LibraryStore.searchHistory = [];
    LibraryStore.fileText = LibraryStore.readFile();
    if (LibraryStore.fileText.length === 0) {
      return;
    }
    try {
      const j = JSON.parse(LibraryStore.fileText) as LibraryFileJson;
      if (j.love !== undefined) {
        LibraryStore.love = playlistFromJson(j.love);
      }
      LibraryStore.love.name = Playlist.LOVE_NAME;
      if (j.history !== undefined) {
        LibraryStore.history = playlistFromJson(j.history);
      }
      LibraryStore.history.name = Playlist.HISTORY_NAME;
      const lists = j.userLists ?? [];
      for (const item of lists) {
        LibraryStore.userLists.push(playlistFromJson(item));
      }
      LibraryStore.searchHistory = j.searchHistory ?? [];
    } catch (e) {
      // 文件损坏，使用空数据
    }
  }

  private static readFile(): string {
    const path = LibraryStore.filePath();
    if (path.length === 0) {
      return '';
    }
    try {
      const f = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      try {
        const stat = fileIo.statSync(f.fd);
        if (stat.size <= 0) {
          return '';
        }
        const buf = new ArrayBuffer(stat.size);
        fileIo.readSync(f.fd, buf);
        return util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf));
      } finally {
        fileIo.closeSync(f);
      }
    } catch (e) {
      return '';
    }
  }

  private static persist(): void {
    const path = LibraryStore.filePath();
    if (path.length === 0) {
      return;
    }
    const json: LibraryFileJson = {
      love: playlistToJson(LibraryStore.love),
      history: playlistToJson(LibraryStore.history),
      userLists: LibraryStore.userLists.map((p: Playlist) => playlistToJson(p)),
      searchHistory: LibraryStore.searchHistory,
    };
    try {
      const f = fileIo.openSync(path,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(f.fd, JSON.stringify(json));
      } finally {
        fileIo.closeSync(f);
      }
    } catch (e) {
      // 写失败不阻塞交互
    }
  }

  static subscribe(cb: () => void): void {
    if (!LibraryStore.listeners.includes(cb)) {
      LibraryStore.listeners.push(cb);
    }
  }

  static unsubscribe(cb: () => void): void {
    const i = LibraryStore.listeners.indexOf(cb);
    if (i >= 0) {
      LibraryStore.listeners.splice(i, 1);
    }
  }

  private static notify(): void {
    for (const cb of LibraryStore.listeners) {
      cb();
    }
  }

  static find(id: string): Playlist | null {
    if (id === Playlist.LOVE) {
      return LibraryStore.love;
    }
    if (id === Playlist.HISTORY) {
      return LibraryStore.history;
    }
    for (const p of LibraryStore.userLists) {
      if (p.id === id) {
        return p;
      }
    }
    return null;
  }

  static isFavorite(trackId: string): boolean {
    return LibraryStore.love.tracks.some((t: Track) => t.id === trackId);
  }

  static toggleFavorite(track: Track): void {
    const exists = LibraryStore.love.tracks.some((t: Track) => t.id === track.id);
    if (exists) {
      LibraryStore.love.tracks = LibraryStore.love.tracks.filter((t: Track) => t.id !== track.id);
    } else {
      const next: Track[] = [track];
      for (const t of LibraryStore.love.tracks) {
        next.push(t);
      }
      LibraryStore.love.tracks = next;
    }
    LibraryStore.love.updatedAt = Date.now();
    LibraryStore.persist();
    LibraryStore.notify();
  }

  static recordHistory(track: Track): void {
    const rest = LibraryStore.history.tracks.filter((t: Track) => t.id !== track.id);
    const next: Track[] = [track];
    for (const t of rest) {
      if (next.length >= 200) {
        break;
      }
      next.push(t);
    }
    LibraryStore.history.tracks = next;
    LibraryStore.history.updatedAt = Date.now();
    LibraryStore.persist();
    LibraryStore.notify();
  }

  static removeFromHistory(trackId: string): void {
    LibraryStore.history.tracks = LibraryStore.history.tracks.filter((t: Track) => t.id !== trackId);
    LibraryStore.history.updatedAt = Date.now();
    LibraryStore.persist();
    LibraryStore.notify();
  }

  static clearHistory(): void {
    LibraryStore.history.tracks = [];
    LibraryStore.history.updatedAt = Date.now();
    LibraryStore.persist();
    LibraryStore.notify();
  }

  /** 记录一次搜索关键词，去重并置顶，最多保留 SEARCH_HISTORY_MAX 条 */
  static addSearchKeyword(word: string): void {
    const kw = word.trim();
    if (kw.length === 0) {
      return;
    }
    const rest = LibraryStore.searchHistory.filter((w: string) => w !== kw);
    LibraryStore.searchHistory = [kw, ...rest].slice(0, LibraryStore.SEARCH_HISTORY_MAX);
    LibraryStore.persist();
  }

  static clearSearchHistory(): void {
    LibraryStore.searchHistory = [];
    LibraryStore.persist();
    LibraryStore.notify();
  }

  static createList(name: string): Playlist {
    const p = new Playlist(Playlist.newId(), name);
    LibraryStore.userLists.push(p);
    LibraryStore.persist();
    LibraryStore.notify();
    return p;
  }

  /** 往某个歌单加歌，自动去重（自建歌单 + 收藏都可以） */
  static addToList(listId: string, track: Track): void {
    const p = LibraryStore.find(listId);
    if (p === null) {
      return;
    }
    if (p.tracks.some((t: Track) => t.id === track.id)) {
      return;
    }
    p.tracks = [track, ...p.tracks];
    p.updatedAt = Date.now();
    LibraryStore.persist();
    LibraryStore.notify();
  }

  static deleteList(id: string): void {
    LibraryStore.userLists = LibraryStore.userLists.filter((p: Playlist) => p.id !== id);
    LibraryStore.persist();
    LibraryStore.notify();
  }

  static removeFromList(listId: string, trackId: string): void {
    const p = LibraryStore.find(listId);
    if (p === null) {
      return;
    }
    p.tracks = p.tracks.filter((t: Track) => t.id !== trackId);
    p.updatedAt = Date.now();
    LibraryStore.persist();
    LibraryStore.notify();
  }
}
