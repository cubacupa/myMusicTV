import { BoardInfo, SonglistInfo, SonglistTag } from '../model/Catalog';
import { HOME_PAGE_ORDER, SourceID } from '../model/Core';
import { Boards } from '../source/BoardCatalog';
import { Songlists } from '../source/SonglistCatalog';

/** 首页顶部大图（每个平台取推荐歌单第一条） */
export class HeroItem {
  songlist: SonglistInfo = new SonglistInfo();
  source: SourceID = SourceID.KW;

  constructor(songlist: SonglistInfo, source: SourceID) {
    this.songlist = songlist;
    this.source = source;
  }
}

export class HomeState {
  isLoading: boolean = false;
  loaded: boolean = false;
  heroes: HeroItem[] = [];
  recommendations: SonglistInfo[] = [];
  boards: BoardInfo[] = [];
  sources: SourceID[] = [];

  clone(): HomeState {
    const s = new HomeState();
    s.isLoading = this.isLoading;
    s.loaded = this.loaded;
    s.heroes = this.heroes.slice();
    s.recommendations = this.recommendations.slice();
    s.boards = this.boards.slice();
    s.sources = this.sources.slice();
    return s;
  }
}

/**
 * 推荐页数据（对应原项目 ui/recommend/HomeStore.kt）：
 * 1. 并行拉取各平台推荐歌单（第一个排序 + 全部标签 + 第 1 页）
 * 2. hero = 每平台第一条
 * 3. 推荐行 = 去掉 hero 后按平台轮流交错，取 12
 * 4. 排行榜 = 并行拉取后按平台配额均衡，取 12
 */
export class HomeStore {
  private static st: HomeState = new HomeState();
  private static lastKey: string = '';
  private static running: boolean = false;

  static current(): HomeState {
    return HomeStore.st;
  }

  static async load(force: boolean = false): Promise<HomeState> {
    const srcs: SourceID[] = HOME_PAGE_ORDER.slice();
    const key = srcs.join(',');
    if (!force && HomeStore.lastKey === key && HomeStore.st.loaded) {
      return HomeStore.st;
    }
    if (!force && HomeStore.running) {
      return HomeStore.st;
    }
    HomeStore.lastKey = key;
    HomeStore.running = true;

    const next = new HomeState();
    next.isLoading = true;
    next.sources = srcs;
    HomeStore.st = next;

    const lists: SonglistInfo[][] = await Promise.all(
      srcs.map(async (s: SourceID): Promise<SonglistInfo[]> => {
        const svc = Songlists.serviceFor(s);
        if (svc === null || svc.orders.length === 0) {
          return [];
        }
        return await svc.fetchRecommended(svc.orders[0], SonglistTag.ALL, 1);
      }));

    const out = new HomeState();
    out.sources = srcs;
    out.isLoading = false;
    out.loaded = true;

    const groups: Map<SourceID, SonglistInfo[]> = new Map<SourceID, SonglistInfo[]>();
    for (let i = 0; i < srcs.length; i++) {
      groups.set(srcs[i], lists[i]);
    }

    // hero：每平台第一条
    for (const s of srcs) {
      const list = groups.get(s);
      if (list !== undefined && list.length > 0) {
        out.heroes.push(new HeroItem(list[0], s));
      }
    }

    // 推荐：去掉首条后按平台轮流取，避免同平台连续
    const recs: SonglistInfo[] = [];
    for (let i = 1; i <= 8 && recs.length < 12; i++) {
      for (const s of srcs) {
        const list = groups.get(s);
        if (list !== undefined && i < list.length && recs.length < 12) {
          recs.push(list[i]);
        }
      }
    }
    out.recommendations = recs;

    // 排行榜：并行 + 配额均衡
    const boardLists: BoardInfo[][] = await Promise.all(
      srcs.map(async (s: SourceID): Promise<BoardInfo[]> => {
        const svc = Boards.serviceFor(s);
        if (svc === null) {
          return [];
        }
        return await svc.fetchBoards();
      }));
    const bySource: Map<SourceID, BoardInfo[]> = new Map<SourceID, BoardInfo[]>();
    for (let i = 0; i < srcs.length; i++) {
      bySource.set(srcs[i], boardLists[i]);
    }
    out.boards = HomeStore.balanceBoards(srcs, bySource, 12);

    HomeStore.st = out;
    HomeStore.running = false;
    return out;
  }

  private static balanceBoards(srcs: SourceID[], bySource: Map<SourceID, BoardInfo[]>,
    totalTarget: number): BoardInfo[] {
    const n = srcs.length;
    if (n === 0) {
      return [];
    }
    const perSource = Math.max(1, Math.floor(totalTarget / n));
    const picked: Map<SourceID, BoardInfo[]> = new Map<SourceID, BoardInfo[]>();
    let taken = 0;
    for (const s of srcs) {
      const list = bySource.get(s) ?? [];
      const part = list.slice(0, perSource);
      picked.set(s, part);
      taken += part.length;
    }
    let remaining = totalTarget - taken;
    let cursor = 0;
    while (remaining > 0 && cursor <= 2 * n) {
      const s = srcs[cursor % n];
      cursor++;
      const list = picked.get(s) ?? [];
      const available = (bySource.get(s) ?? []).length;
      if (list.length < available) {
        const grown = list.slice();
        grown.push((bySource.get(s) ?? [])[list.length]);
        picked.set(s, grown);
        remaining--;
      }
    }
    const out: BoardInfo[] = [];
    for (const s of srcs) {
      for (const b of picked.get(s) ?? []) {
        out.push(b);
      }
    }
    return out;
  }
}
