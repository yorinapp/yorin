import type { NovelKind, NovelLibraryEntry } from './api';

/** The Novels library's own view (not synced): chips, sort and the category tab. */
export type NovelSort = 'lastRead' | 'title' | 'dateAdded' | 'lastUpdated' | 'unread';
export type NovelChip = 'web' | 'light' | 'book' | 'downloaded' | 'unread';

export const novelChips: { id: NovelChip; label: string }[] = [
  { id: 'web', label: 'Web novel' },
  { id: 'light', label: 'Light novel' },
  { id: 'book', label: 'Book' },
  { id: 'downloaded', label: 'Downloaded' },
  { id: 'unread', label: 'Unread' },
];

export const novelSorts: { id: NovelSort; label: string }[] = [
  { id: 'lastRead', label: 'Last read' },
  { id: 'title', label: 'Title' },
  { id: 'dateAdded', label: 'Date added' },
  { id: 'lastUpdated', label: 'Latest chapter' },
  { id: 'unread', label: 'Unread chapters' },
];

export type NovelView = { chips: NovelChip[]; sort: NovelSort; ascending: boolean; category: string };

export const novelViewDefaults: NovelView = {
  chips: [],
  sort: 'lastRead',
  ascending: false,
  category: 'all',
};

const KEY = 'yorin.novels.library';

export function loadView(): NovelView {
  try {
    const raw = JSON.parse(localStorage.getItem(KEY) ?? '{}') as Partial<NovelView>;
    return {
      chips: Array.isArray(raw.chips) ? raw.chips.filter((c) => novelChips.some((x) => x.id === c)) : [],
      sort: novelSorts.some((s) => s.id === raw.sort) ? raw.sort! : novelViewDefaults.sort,
      ascending: typeof raw.ascending === 'boolean' ? raw.ascending : novelViewDefaults.ascending,
      category: typeof raw.category === 'string' ? raw.category : 'all',
    };
  } catch {
    return { ...novelViewDefaults };
  }
}

export function saveView(v: NovelView) {
  try {
    localStorage.setItem(KEY, JSON.stringify(v));
  } catch {
    /* storage off: the view lasts this visit */
  }
}

const natural = new Intl.Collator(undefined, { numeric: true, sensitivity: 'base' });

/**
 * Applies the chips (kind chips are "any of", Downloaded and Unread each narrow further), the category tab
 * (`all`, `0` for no category, or an id) and the search text.
 */
export function filterNovels(
  entries: NovelLibraryEntry[],
  view: Pick<NovelView, 'chips' | 'category'>,
  downloaded: ReadonlySet<number>,
  query = '',
): NovelLibraryEntry[] {
  const kinds = view.chips.filter((c): c is NovelKind => c === 'web' || c === 'light' || c === 'book');
  const q = query.trim().toLowerCase();
  return entries.filter((e) => {
    if (kinds.length && !kinds.includes(e.kind)) return false;
    if (view.chips.includes('downloaded') && !downloaded.has(e.id)) return false;
    if (view.chips.includes('unread') && e.unread === 0) return false;
    if (view.category === '0' && e.categoryIds.length) return false;
    if (view.category !== 'all' && view.category !== '0' && !e.categoryIds.includes(Number(view.category))) {
      return false;
    }
    if (q && !`${e.title} ${e.author ?? ''}`.toLowerCase().includes(q)) return false;
    return true;
  });
}

export function sortNovels(
  entries: NovelLibraryEntry[],
  sort: NovelSort,
  ascending: boolean,
): NovelLibraryEntry[] {
  const key: Record<NovelSort, (a: NovelLibraryEntry, b: NovelLibraryEntry) => number> = {
    title: (a, b) => natural.compare(a.title, b.title),
    lastRead: (a, b) => a.lastRead - b.lastRead,
    dateAdded: (a, b) => a.dateAdded - b.dateAdded,
    lastUpdated: (a, b) => a.latestFetch - b.latestFetch,
    unread: (a, b) => a.unread - b.unread,
  };
  const out = [...entries].sort((a, b) => key[sort](a, b) || natural.compare(a.title, b.title));
  return ascending ? out : out.reverse();
}

/** Picking a sort: Title reads A to Z, the rest newest or biggest first. */
export const defaultAscending = (sort: NovelSort) => sort === 'title';
