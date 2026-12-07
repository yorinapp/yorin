import type { Category, LibraryEntry } from '$lib/api/types';
import { decodeSmartCategories, type SmartCategory } from './smart';

/** Library display, sort and filter choices (persisted in the `library` settings group). */
export type LibrarySort = 'title' | 'lastRead' | 'lastUpdated' | 'unread' | 'total' | 'dateAdded';
export type LibraryDisplay = 'comfortable' | 'compact' | 'list';
/** 0 = ignore, 1 = only, 2 = exclude (as the source tri-state filters). */
export type Tri = 0 | 1 | 2;

export type LibraryFilters = {
  unread: Tri;
  started: Tri;
  completed: Tri;
  bookmarked: Tri;
  /** Titles with a finished chapter download. */
  downloaded: Tri;
  /** Titles on any tracker. */
  tracked: Tri;
  /** Per tracker (`manga_sync.sync_id` as a string): only titles on it, or none of them. */
  trackers: Record<string, Tri>;
  /** Sources whose titles are hidden (so newly installed sources show by default). */
  hiddenSources: string[];
};

export type LibraryPrefs = {
  display: LibraryDisplay;
  /** Cover width in grids, px. */
  coverSize: number;
  unreadBadge: boolean;
  sourceBadge: boolean;
  /** A download mark on titles with downloaded chapters. */
  downloadedBadge: boolean;
  /** The source's language on the cover. */
  languageBadge: boolean;
  /** Sort and filters per category instead of one for the library (`views`, by category key). */
  perCategory: boolean;
  views: Record<string, Partial<MangaView>>;
  /** Collapsed sections in the Sections layout, by category key. */
  collapsed: string[];
  sort: LibrarySort;
  ascending: boolean;
  filters: LibraryFilters;
  /** The last category tab (0 = Default, negative = a smart category). */
  category: number;
  /** Smart categories in the user's order (`./smart.ts`; the phones' `library_smart_categories`). */
  smartCategories: SmartCategory[];
  /**
   * "Hide Default when smart categories cover it" (the phones' `library_hide_covered_default`). A local display
   * preference: never synced, and no title's categories change.
   */
  hideCoveredDefault: boolean;
};

/** What each category can remember for itself. */
export type MangaView = { sort: LibrarySort; ascending: boolean; filters: LibraryFilters };

export const COVER_MIN = 104;
export const COVER_MAX = 220;

export const libraryDefaults: LibraryPrefs = {
  display: 'comfortable',
  coverSize: 150,
  unreadBadge: true,
  sourceBadge: false,
  downloadedBadge: false,
  languageBadge: false,
  perCategory: false,
  views: {},
  collapsed: [],
  sort: 'lastRead',
  ascending: false,
  filters: {
    unread: 0,
    started: 0,
    completed: 0,
    bookmarked: 0,
    downloaded: 0,
    tracked: 0,
    trackers: {},
    hiddenSources: [],
  },
  category: -1,
  smartCategories: [],
  hideCoveredDefault: false,
};

export const sortOptions: { value: LibrarySort; label: string }[] = [
  { value: 'title', label: 'Title' },
  { value: 'lastRead', label: 'Last read' },
  { value: 'lastUpdated', label: 'Last updated' },
  { value: 'unread', label: 'Unread count' },
  { value: 'total', label: 'Total chapters' },
  { value: 'dateAdded', label: 'Date added' },
];

const isTri = (v: unknown): v is Tri => v === 0 || v === 1 || v === 2;
const oneOf =
  <T extends string>(...values: T[]) =>
  (v: unknown): v is T =>
    typeof v === 'string' && (values as string[]).includes(v);
const isSort = oneOf<LibrarySort>('title', 'lastRead', 'lastUpdated', 'unread', 'total', 'dateAdded');
const isDisplay = oneOf<LibraryDisplay>('comfortable', 'compact', 'list');

/** Keeps each stored field that validates; the rest fall back to the defaults. */
export function sanitizeLibraryPrefs(raw: unknown): LibraryPrefs {
  const out: LibraryPrefs = structuredClone(libraryDefaults);
  if (typeof raw !== 'object' || raw === null) return out;
  const v = raw as Record<string, unknown>;
  if (isDisplay(v.display)) out.display = v.display;
  if (typeof v.coverSize === 'number' && v.coverSize >= COVER_MIN && v.coverSize <= COVER_MAX) {
    out.coverSize = Math.round(v.coverSize);
  }
  if (typeof v.unreadBadge === 'boolean') out.unreadBadge = v.unreadBadge;
  if (typeof v.sourceBadge === 'boolean') out.sourceBadge = v.sourceBadge;
  if (typeof v.downloadedBadge === 'boolean') out.downloadedBadge = v.downloadedBadge;
  if (typeof v.languageBadge === 'boolean') out.languageBadge = v.languageBadge;
  if (typeof v.perCategory === 'boolean') out.perCategory = v.perCategory;
  if (typeof v.views === 'object' && v.views !== null) {
    for (const [k, view] of Object.entries(v.views as Record<string, unknown>)) {
      if (typeof view !== 'object' || view === null) continue;
      const w = view as Record<string, unknown>;
      const own: Partial<MangaView> = {};
      if (isSort(w.sort)) own.sort = w.sort;
      if (typeof w.ascending === 'boolean') own.ascending = w.ascending;
      if (typeof w.filters === 'object' && w.filters !== null) {
        own.filters = sanitizeFilters(w.filters as Record<string, unknown>);
      }
      out.views[k] = own;
    }
  }
  if (Array.isArray(v.collapsed))
    out.collapsed = v.collapsed.filter((k): k is string => typeof k === 'string');
  if (isSort(v.sort)) out.sort = v.sort;
  if (typeof v.ascending === 'boolean') out.ascending = v.ascending;
  if (typeof v.category === 'number' && Number.isInteger(v.category)) out.category = v.category;
  out.smartCategories = decodeSmartCategories(v.smartCategories);
  if (typeof v.hideCoveredDefault === 'boolean') out.hideCoveredDefault = v.hideCoveredDefault;
  const f = v.filters;
  if (typeof f === 'object' && f !== null) out.filters = sanitizeFilters(f as Record<string, unknown>);
  return out;
}

function sanitizeFilters(fv: Record<string, unknown>): LibraryFilters {
  const out = structuredClone(libraryDefaults.filters);
  for (const k of triFilterKeys) {
    if (isTri(fv[k])) out[k] = fv[k];
  }
  if (typeof fv.trackers === 'object' && fv.trackers !== null) {
    for (const [id, t] of Object.entries(fv.trackers as Record<string, unknown>)) {
      if (isTri(t) && t !== 0) out.trackers[id] = t;
    }
  }
  if (Array.isArray(fv.hiddenSources)) {
    out.hiddenSources = fv.hiddenSources.filter((s): s is string => typeof s === 'string');
  }
  return out;
}

const pass = (tri: Tri, value: boolean) => tri === 0 || (tri === 1 ? value : !value);

/** The library's own tri-state filters (Filter › Status and the quick filter chips). */
export type TriFilterKey = 'unread' | 'started' | 'completed' | 'bookmarked' | 'downloaded' | 'tracked';
export const triFilterKeys: TriFilterKey[] = [
  'unread',
  'started',
  'completed',
  'bookmarked',
  'downloaded',
  'tracked',
];

/** Completed or finished on the source. */
export const isCompleted = (e: Pick<LibraryEntry, 'status'>) => e.status === 2 || e.status === 4;

/** What the filters need beyond the entry: titles with downloaded chapters (without it, Downloaded is ignored). */
export type FilterContext = { downloadedIds?: ReadonlySet<number> };

export function filterEntries(
  entries: LibraryEntry[],
  f: LibraryFilters,
  ctx: FilterContext = {},
): LibraryEntry[] {
  const hidden = new Set(f.hiddenSources);
  const trackers = Object.entries(f.trackers ?? {}).filter(([, t]) => t !== 0);
  const downloaded = ctx.downloadedIds;
  return entries.filter(
    (e) =>
      !hidden.has(e.sourceId) &&
      pass(f.unread, e.unread > 0) &&
      pass(f.started, e.readCount > 0) &&
      pass(f.completed, isCompleted(e)) &&
      pass(f.bookmarked, e.bookmarks > 0) &&
      (!downloaded || pass(f.downloaded ?? 0, downloaded.has(e.id))) &&
      pass(f.tracked ?? 0, (e.tracks ?? []).length > 0) &&
      trackers.every(([id, t]) =>
        pass(
          t,
          (e.tracks ?? []).some((x) => String(x.syncId) === id),
        ),
      ),
  );
}

export function activeFilterCount(f: LibraryFilters): number {
  return (
    triFilterKeys.filter((k) => (f[k] ?? 0) !== 0).length +
    Object.values(f.trackers ?? {}).filter((t) => t !== 0).length +
    (f.hiddenSources.length ? 1 : 0)
  );
}

/** Trackers by `manga_sync.sync_id` (Mihon's numbering, which iOS keeps). */
export const trackerNames: Record<number, string> = {
  1: 'MyAnimeList',
  2: 'AniList',
  3: 'Kitsu',
  4: 'Shikimori',
  5: 'Bangumi',
  6: 'Komga',
  7: 'MangaUpdates',
  8: 'Kavita',
  9: 'Suwayomi',
};

/** The trackers titles in the library are on, with how many titles each, by name. */
export function libraryTrackers(entries: LibraryEntry[]): { id: string; name: string; count: number }[] {
  const counts = new Map<number, number>();
  for (const e of entries) {
    for (const id of new Set((e.tracks ?? []).map((t) => t.syncId)))
      counts.set(id, (counts.get(id) ?? 0) + 1);
  }
  return [...counts]
    .map(([id, count]) => ({ id: String(id), name: trackerNames[id] ?? `Tracker ${id}`, count }))
    .sort((a, b) => a.name.localeCompare(b.name));
}

/** A source of the library as the Filter tab lists it. */
export type LibrarySourceRow = {
  id: string;
  /** "<name> · <server>" for a Suwayomi source. */
  name: string;
  lang: string;
  iconUrl: string | null;
  local: boolean;
  /** Not installed here (any more): named from the database, else "Unknown source". */
  missing: boolean;
  count: number;
};

type InstalledSource = {
  id: string;
  name: string;
  lang: string;
  iconUrl?: string | null;
  isLocal?: boolean;
  serverName?: string | null;
};

const numeric = /^-?\d+$/;

/**
 * The sources of the library's titles with names, icons and languages from the installed sources (Suwayomi ones as
 * "<name> · <server>", Local by name), else the name the database kept; never a bare id. Sorted by name.
 */
export function librarySources(entries: LibraryEntry[], installed: InstalledSource[]): LibrarySourceRow[] {
  const byId = new Map(installed.map((s) => [s.id, s]));
  const rows = new Map<string, LibrarySourceRow>();
  for (const e of entries) {
    const row = rows.get(e.sourceId);
    if (row) {
      row.count += 1;
      continue;
    }
    const s = byId.get(e.sourceId);
    const local = e.sourceId === '0' || !!s?.isLocal;
    const stored = e.sourceName.trim();
    const name = s
      ? s.serverName
        ? `${s.name} · ${s.serverName}`
        : s.name
      : local
        ? 'Local source'
        : stored && stored !== e.sourceId && !numeric.test(stored)
          ? stored
          : 'Unknown source';
    rows.set(e.sourceId, {
      id: e.sourceId,
      name,
      lang: s?.lang ?? '',
      iconUrl: s?.iconUrl ?? null,
      local,
      missing: !s && !local,
      count: 1,
    });
  }
  return [...rows.values()].sort((a, b) => collator.compare(a.name, b.name));
}

const collator = new Intl.Collator('en', { sensitivity: 'base', numeric: true });

function key(e: LibraryEntry, sort: LibrarySort): number {
  switch (sort) {
    case 'lastRead':
      return e.lastRead;
    case 'lastUpdated':
      return e.latestFetch || e.lastUpdate;
    case 'unread':
      return e.unread;
    case 'total':
      return e.total;
    case 'dateAdded':
      return e.dateAdded;
    default:
      return 0;
  }
}

/**
 * Sorted copy; ties fall back to the title so the order is stable. `titleOf` is the title as shown (English titles
 * sort by the English one).
 */
export function sortEntries(
  entries: LibraryEntry[],
  sort: LibrarySort,
  ascending: boolean,
  titleOf: (e: LibraryEntry) => string = (e) => e.title,
): LibraryEntry[] {
  const dir = ascending ? 1 : -1;
  return [...entries].sort((a, b) => {
    const byTitle = collator.compare(titleOf(a), titleOf(b));
    if (sort === 'title') return byTitle * dir;
    const d = key(a, sort) - key(b, sort);
    return d !== 0 ? d * dir : byTitle;
  });
}

export const DEFAULT_CATEGORY: Category = { id: 0, name: 'Default', sort: -1, flags: 0 };

/** Entries of one category tab (0 = Default: titles in no category). */
export function inCategory(entries: LibraryEntry[], categoryId: number): LibraryEntry[] {
  return categoryId === 0
    ? entries.filter((e) => e.categoryIds.length === 0)
    : entries.filter((e) => e.categoryIds.includes(categoryId));
}

/**
 * The tabs to show: user categories in order, with Default first when it holds titles or there are no
 * categories at all (as Mihon). A system category with id 0 from the core is folded into Default.
 */
export function visibleCategories(categories: Category[], entries: LibraryEntry[]): Category[] {
  const user = categories.filter((c) => c.id !== 0).sort((a, b) => a.sort - b.sort);
  const hasDefault = entries.some((e) => e.categoryIds.length === 0);
  return hasDefault || user.length === 0 ? [DEFAULT_CATEGORY, ...user] : user;
}

/**
 * Entries in the order the FTS search returned their ids; ids not in `entries` are dropped. Entries `alsoMatches`
 * (their English title matches the query) follow, so a series is found by either name.
 */
export function inSearchOrder(
  entries: LibraryEntry[],
  ids: number[],
  alsoMatches: (e: LibraryEntry) => boolean = () => false,
): LibraryEntry[] {
  const byId = new Map(entries.map((e) => [e.id, e]));
  const found = ids.map((id) => byId.get(id)).filter((e): e is LibraryEntry => !!e);
  const seen = new Set(ids);
  return [...found, ...entries.filter((e) => !seen.has(e.id) && alsoMatches(e))];
}

/** Indexes from a to b inclusive, either direction (shift-click ranges). */
export function range(a: number, b: number): number[] {
  const [lo, hi] = a <= b ? [a, b] : [b, a];
  return Array.from({ length: hi - lo + 1 }, (_, i) => lo + i);
}
