/**
 * Get more, the Add dialog's pick list and the big-repo view (docs/sources-page.md): what a repo offers, grouped by
 * language. Your languages come first, in your order, and open; the rest are folded, largest first. Popular sources lead
 * inside a group. Sources the device can't run are left out and counted; installed ones are skipped. A pure function
 * pinned by `contracts/fixtures/sources/group-cases.json`.
 */

export interface AvailableSource {
  id: string;
  name: string;
  /** A language code (`en`, `pt-BR`); `multi`, `all` and an empty code are one: `all`. */
  lang: string;
  popular?: boolean;
  /** False → this device can't run it. Left out, and counted. */
  runnable?: boolean;
  installed?: boolean;
  /** Seconds (or any growing number) of the last update, for "Newest". */
  updated?: number;
}

export type SortOrder = 'popular' | 'az' | 'newest';

export interface LanguageSection<T extends AvailableSource = AvailableSource> {
  lang: string;
  /** One of your languages: open. */
  open: boolean;
  count: number;
  sources: T[];
}

export interface Grouped<T extends AvailableSource = AvailableSource> {
  sections: LanguageSection<T>[];
  /** Sources left out because the device can't run them. */
  leftOut: number;
  /** Sources in the sections. */
  total: number;
}

/** Rows an open section shows before "Show N more". */
export const VISIBLE_ROWS = 5;

const norm = (lang: string) => {
  const l = lang.trim().toLowerCase();
  return l === '' || l === 'multi' || l === 'all' ? 'all' : l;
};
const code = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0);

function compare<T extends AvailableSource>(order: SortOrder) {
  return (a: T, b: T) => {
    const lead =
      order === 'popular'
        ? Number(!!b.popular) - Number(!!a.popular)
        : order === 'newest'
          ? (b.updated ?? 0) - (a.updated ?? 0)
          : 0;
    return lead || code(a.name.toLowerCase(), b.name.toLowerCase()) || code(a.id, b.id);
  };
}

export function groupAvailable<T extends AvailableSource>(
  sources: T[],
  languages: string[],
  order: SortOrder = 'popular',
  /** The big-repo view lists installed sources too (marked Installed); Get more and the Add sheet skip them. */
  keepInstalled = false,
): Grouped<T> {
  const offered = keepInstalled ? sources : sources.filter((s) => !s.installed);
  const runnable = offered.filter((s) => s.runnable !== false);
  const byLang = new Map<string, T[]>();
  for (const s of runnable) {
    const key = norm(s.lang);
    byLang.set(key, [...(byLang.get(key) ?? []), s]);
  }
  const sort = compare<T>(order);
  const make = (lang: string, list: T[], open: boolean): LanguageSection<T> => ({
    lang,
    open,
    count: list.length,
    sources: [...list].sort(sort),
  });

  const sections: LanguageSection<T>[] = [];
  const taken = new Set<string>();
  for (const picked of languages) {
    const key = norm(picked);
    const list = byLang.get(key);
    if (!list || taken.has(key)) continue;
    taken.add(key);
    sections.push(make(key === 'all' ? 'all' : picked, list, true));
  }
  const rest = [...byLang.entries()]
    .filter(([key]) => !taken.has(key))
    .sort(([a, la], [b, lb]) => lb.length - la.length || code(a, b));
  for (const [key, list] of rest) sections.push(make(key, list, false));
  return { sections, leftOut: offered.length - runnable.length, total: runnable.length };
}

/** Rows an open section shows first (5), none for a folded one. */
export const visibleRows = (s: LanguageSection) => (s.open ? Math.min(VISIBLE_ROWS, s.count) : 0);

/** The popular sources of the open sections: the ones the Add sheet ticks before you choose. */
export const tickedIds = (g: Grouped): string[] =>
  g.sections.filter((s) => s.open).flatMap((s) => s.sources.filter((x) => x.popular).map((x) => x.id));
