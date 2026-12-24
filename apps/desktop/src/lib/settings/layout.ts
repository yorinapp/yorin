/**
 * Personalised layout (Settings › Library › Layout, the Library's Customize sheet): which quick filter chips, Library
 * panels and Home rows show, and in what order. Each list keeps every known id exactly once; the defaults are the
 * look from before it was customisable.
 */
export type LayoutItem<T extends string> = { id: T; on: boolean };

/** The manga library's quick filter chips under the header (the same tri-state filters as the Filter tab). */
export type QuickFilterId =
  'unread' | 'started' | 'completed' | 'bookmarked' | 'downloaded' | 'tracked' | 'stalled';
/** The manga library's panels above the grid. */
export type MangaPanelId = 'quickFilters' | 'upNext';
/** The Anime and Movies & TV libraries' panels above the grid. */
export type VideoPanelId = 'upNext' | 'servers' | 'status';
/** Home's rows under the hero. The hero always sits at the top; quick links live in it while it shows. */
export type HomeRowId = 'hero' | 'quickLinks' | 'continue' | 'recent' | 'airing' | 'because' | 'trending';

export type LayoutPrefs = {
  quickFilters: LayoutItem<QuickFilterId>[];
  mangaPanels: LayoutItem<MangaPanelId>[];
  videoPanels: LayoutItem<VideoPanelId>[];
  homeRows: LayoutItem<HomeRowId>[];
};

export const quickFilterLabels: Record<QuickFilterId, string> = {
  unread: 'Unread',
  started: 'Started',
  completed: 'Completed',
  bookmarked: 'Bookmarked',
  downloaded: 'Downloaded',
  tracked: 'Tracked',
  stalled: 'Stalled',
};
export const mangaPanelLabels: Record<MangaPanelId, string> = {
  quickFilters: 'Quick filters',
  upNext: 'Up next',
};
export const videoPanelLabels: Record<VideoPanelId, string> = {
  upNext: 'Up next',
  servers: 'Your servers',
  status: 'Status chips',
};
export const homeRowLabels: Record<HomeRowId, string> = {
  hero: 'Trending hero',
  quickLinks: 'Quick links',
  continue: 'Continue',
  recent: 'Recently added',
  airing: 'Airing today',
  because: 'Because you liked',
  trending: 'Trending',
};

const items = <T extends string>(on: T[], off: T[] = []): LayoutItem<T>[] => [
  ...on.map((id) => ({ id, on: true })),
  ...off.map((id) => ({ id, on: false })),
];

export const layoutDefaults: LayoutPrefs = {
  quickFilters: items<QuickFilterId>(
    ['unread', 'started', 'completed', 'bookmarked'],
    ['downloaded', 'tracked', 'stalled'],
  ),
  mangaPanels: items<MangaPanelId>(['quickFilters', 'upNext']),
  videoPanels: items<VideoPanelId>(['upNext', 'servers', 'status']),
  // "Recently added" is opt-in: it sits after Continue but starts off.
  homeRows: items<HomeRowId>(['hero', 'quickLinks', 'continue', 'airing', 'because', 'trending']).flatMap(
    (i) => (i.id === 'continue' ? [i, { id: 'recent' as const, on: false }] : [i]),
  ),
};

/**
 * Keeps the stored order of known ids (each once, with a boolean `on`), then appends the ids it lacks with their
 * default visibility, so a row added in a later version shows up where it belongs by default.
 */
export function sanitizeItems<T extends string>(raw: unknown, defaults: LayoutItem<T>[]): LayoutItem<T>[] {
  const known = new Map(defaults.map((d) => [d.id as string, d]));
  const out: LayoutItem<T>[] = [];
  const seen = new Set<string>();
  if (Array.isArray(raw)) {
    for (const r of raw) {
      if (typeof r !== 'object' || r === null) continue;
      const { id, on } = r as Record<string, unknown>;
      if (typeof id !== 'string' || !known.has(id) || seen.has(id)) continue;
      seen.add(id);
      out.push({ id: id as T, on: typeof on === 'boolean' ? on : known.get(id)!.on });
    }
  }
  for (const d of defaults) if (!seen.has(d.id)) out.push({ ...d });
  return out;
}

/** A stored Home layout from before "Recently added" gets it right after Continue, switched off. */
function withRecentAfterContinue(list: LayoutItem<HomeRowId>[], raw: unknown): LayoutItem<HomeRowId>[] {
  const stored = Array.isArray(raw) && raw.some((r) => (r as { id?: unknown } | null)?.id === 'recent');
  if (stored || !Array.isArray(raw)) return list;
  const recent = list.find((i) => i.id === 'recent');
  const rest = list.filter((i) => i.id !== 'recent');
  const at = rest.findIndex((i) => i.id === 'continue');
  if (!recent || at < 0) return list;
  rest.splice(at + 1, 0, recent);
  return rest;
}

export function sanitizeLayout(raw: unknown): LayoutPrefs {
  const v = (typeof raw === 'object' && raw !== null ? raw : {}) as Record<string, unknown>;
  return {
    quickFilters: sanitizeItems(v.quickFilters, layoutDefaults.quickFilters),
    mangaPanels: sanitizeItems(v.mangaPanels, layoutDefaults.mangaPanels),
    videoPanels: sanitizeItems(v.videoPanels, layoutDefaults.videoPanels),
    homeRows: withRecentAfterContinue(sanitizeItems(v.homeRows, layoutDefaults.homeRows), v.homeRows),
  };
}

/** The ids switched on, in order. */
export const shownIds = <T extends string>(list: LayoutItem<T>[]): T[] =>
  list.filter((i) => i.on).map((i) => i.id);

export const isShown = <T extends string>(list: LayoutItem<T>[], id: T): boolean =>
  list.some((i) => i.id === id && i.on);

/** A copy with the item at `from` moved to `to` (clamped). */
export function moved<T>(list: T[], from: number, to: number): T[] {
  const next = [...list];
  const clamped = Math.max(0, Math.min(next.length - 1, to));
  if (from < 0 || from >= next.length || from === clamped) return next;
  const [item] = next.splice(from, 1);
  next.splice(clamped, 0, item!);
  return next;
}

/** A copy with `id` switched on or off. */
export const toggledItem = <T extends string>(list: LayoutItem<T>[], id: T, on: boolean): LayoutItem<T>[] =>
  list.map((i) => (i.id === id ? { ...i, on } : i));
