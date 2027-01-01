/**
 * Customizable title pages (port of iOS `TitlePageSettings.swift`, design `docs/design/title-pages`): how one kind of
 * title page lays out its button bar, the top right (Share and ⋯), the ⋯ menu and the second title. Pure data and
 * rules; `TitleBar.svelte` draws it and Settings › Appearance › Title pages edits it.
 */

export type TitlePageKind = 'manga' | 'anime' | 'movies' | 'books';
export const titlePageKinds: TitlePageKind[] = ['manga', 'anime', 'movies', 'books'];
export const kindLabels: Record<TitlePageKind, string> = {
  manga: 'Manga',
  anime: 'Anime',
  movies: 'Movies',
  books: 'Books',
};

/** One glass capsule with hairline dividers, a card per button, or round buttons with the label under. */
export type TitleBarStyle = 'connected' | 'tiles' | 'compact';
export const barStyles: TitleBarStyle[] = ['connected', 'tiles', 'compact'];
export const barStyleLabels: Record<TitleBarStyle, string> = {
  connected: 'Connected',
  tiles: 'Tiles',
  compact: 'Compact',
};
/** How many buttons fit: the bar shows the first ones and leaves the rest to the ⋯ menu. */
export const maxButtons: Record<TitleBarStyle, number> = { connected: 5, tiles: 4, compact: 5 };

/** The theme's accent, or the text colour (an active button keeps the accent). */
export type TitleIconColor = 'theme' | 'white';
export const iconColorLabels: Record<TitleIconColor, string> = { theme: 'Theme colour', white: 'White' };

export type TitleAction =
  'library' | 'tracking' | 'webView' | 'share' | 'trailer' | 'download' | 'selectChapters' | 'edit';
export const allActions: TitleAction[] = [
  'library',
  'tracking',
  'webView',
  'share',
  'trailer',
  'download',
  'selectChapters',
  'edit',
];
export const actionLabels: Record<TitleAction, string> = {
  library: 'Library',
  tracking: 'Tracking',
  webView: 'WebView',
  share: 'Share',
  trailer: 'Trailer',
  download: 'Download',
  selectChapters: 'Select',
  edit: 'Edit',
};
export const actionIcons: Record<TitleAction, string> = {
  library: 'heart',
  tracking: 'retry',
  webView: 'globe',
  share: 'share',
  trailer: 'play-circle',
  download: 'download',
  selectChapters: 'check-circle',
  edit: 'pencil',
};

/** The actions a kind of page can show, in the order the Add list has them. */
export function availableActions(kind: TitlePageKind): TitleAction[] {
  switch (kind) {
    case 'manga':
      return ['library', 'tracking', 'webView', 'share', 'download', 'selectChapters', 'edit'];
    case 'anime':
      return ['library', 'tracking', 'webView', 'share', 'download', 'selectChapters'];
    case 'movies':
      return ['library', 'tracking', 'trailer', 'webView', 'share', 'download', 'selectChapters'];
    case 'books':
      return ['library', 'tracking', 'webView', 'share', 'download'];
  }
}

export type TitleMenuItem = { id: string; title: string; icon: string };

/**
 * The ⋯ menu's entries each kind of page has, in their default order (a page leaves out those that don't apply to
 * the title). An id that is also a bar action moves out of the menu while that action is in the bar.
 */
export function menuItems(kind: TitlePageKind): TitleMenuItem[] {
  const item = (id: string, title: string, icon: string): TitleMenuItem => ({ id, title, icon });
  switch (kind) {
    case 'manga':
      return [
        item('selectChapters', 'Select chapters', 'check-circle'),
        item('suggestions', 'Suggestions', 'sparkles'),
        item('recommendations', 'Recommendations', 'star'),
        item('editCategories', 'Edit categories', 'folder'),
        item('edit', 'Edit', 'pencil'),
        item('updateFrequency', 'Update frequency', 'calendar'),
        item('migrate', 'Migrate', 'retry'),
        item('recommend', 'Recommend to a friend', 'send'),
        item('markAllRead', 'Mark all as read', 'eye'),
        item('download', 'Download', 'download'),
      ];
    case 'anime':
    case 'movies':
      return [
        // Movies & TV keep TMDB's "More like this" instead.
        ...(kind === 'anime' ? [item('recommendations', 'Recommendations', 'star')] : []),
        item('refresh', 'Refresh', 'refresh'),
        item('markWatched', 'Mark as watched', 'check-circle'),
        item('download', 'Download', 'download'),
        item('editCategories', 'Edit categories', 'folder'),
        item('tracking', 'Tracking', 'retry'),
        item('matchAniList', 'Match with AniList', 'link'),
        item('recommend', 'Recommend to a friend', 'send'),
        item('share', 'Share', 'share'),
        item('openBrowser', 'Open in browser', 'external'),
      ];
    case 'books':
      return [
        item('webView', 'Open in WebView', 'globe'),
        item('searchElsewhere', 'Search elsewhere', 'search'),
        item('details', 'Find details', 'link'),
        item('editCategories', 'Edit categories', 'folder'),
        item('download', 'Download', 'download'),
        item('sourceTools', 'Refresh and kind', 'refresh'),
        item('markRead', 'Mark all as read', 'check-circle'),
      ];
  }
}

export type TitlePageLayout = {
  barStyle: TitleBarStyle;
  iconColor: TitleIconColor;
  /** The bar's buttons in order; the bar shows those that apply to the title, up to the style's maximum. */
  barButtons: TitleAction[];
  /** Share sits next to ⋯ at the top right (and leaves the bar). */
  topShare: boolean;
  /** ⋯ menu entries hidden, and the order chosen; entries not listed keep their default place after. */
  menuHidden: string[];
  menuOrder: string[];
  /** A second title under the name, when the title has another one. */
  showOtherTitle: boolean;
};

/** Library · Tracking · WebView everywhere, with the Trailer for movies and TV; Share at the top right. */
export function layoutDefaults(kind: TitlePageKind): TitlePageLayout {
  return {
    barStyle: 'connected',
    iconColor: 'theme',
    barButtons:
      kind === 'movies' ? ['library', 'tracking', 'trailer', 'webView'] : ['library', 'tracking', 'webView'],
    topShare: true,
    menuHidden: [],
    menuOrder: [],
    showOtherTitle: true,
  };
}

/** Connected puts the label beside the icon up to three buttons, and under it for four or five. */
export function labelsBeside(count: number): boolean {
  return count <= 3;
}

/** The bar's buttons for a page that offers `available` for this title, in the chosen order, cut to what fits. */
export function shownButtons(layout: TitlePageLayout, available: ReadonlySet<TitleAction>): TitleAction[] {
  return layout.barButtons
    .filter((a) => available.has(a) && !(layout.topShare && a === 'share'))
    .slice(0, maxButtons[layout.barStyle]);
}

export function isAction(id: string): id is TitleAction {
  return (allActions as string[]).includes(id);
}

/** `defaults` in the chosen order, hidden ones included: the saved order first, entries it doesn't know after. */
export function arranged(layout: TitlePageLayout, defaults: string[]): string[] {
  return [
    ...layout.menuOrder.filter((id) => defaults.includes(id)),
    ...defaults.filter((id) => !layout.menuOrder.includes(id)),
  ];
}

/** The ⋯ entries to show, in order: not the bar's actions, not the hidden ones. */
export function visibleMenu(layout: TitlePageLayout, defaults: string[]): string[] {
  return arranged(
    layout,
    defaults.filter((id) => !isAction(id)),
  ).filter((id) => !layout.menuHidden.includes(id));
}

/** Menu entries that live elsewhere on the page: the bar's actions, and Share at the top right. */
export function taken(inBar: TitleAction[], topShare: boolean): Set<string> {
  return new Set<string>([...inBar, ...(topShare ? ['share'] : [])]);
}

/** The actions the ⋯ menu carries at its top: every action not in the bar (and, with Share on top, not Share). */
export function pinned(inBar: TitleAction[], topShare: boolean): TitleAction[] {
  const t = taken(inBar, topShare);
  return allActions.filter((a) => !t.has(a));
}

/** `full` with the elements of `shown` replaced, in their places, by `reordered`; the others keep their position. */
export function merged<T>(full: T[], shown: T[], reordered: T[]): T[] {
  const set = new Set(shown);
  let i = 0;
  return full.map((x) => (set.has(x) ? (reordered[i++] ?? x) : x));
}

/** The second title to show under `shown`: `other` when it is switched on and really differs. */
export function otherTitle(shown: string, other: string | null | undefined, enabled: boolean): string | null {
  if (!enabled || !other) return null;
  const clean = other.trim();
  const fold = (s: string) =>
    s
      .trim()
      .normalize('NFD')
      .replace(/\p{Diacritic}/gu, '')
      .toLowerCase();
  return !clean || fold(clean) === fold(shown) ? null : clean;
}

/** Reads leniently, so a newer version's layout keeps what is understood instead of resetting. */
export function sanitizeLayout(input: unknown, kind: TitlePageKind): TitlePageLayout {
  const d = layoutDefaults(kind);
  if (typeof input !== 'object' || input === null) return d;
  const o = input as Record<string, unknown>;
  const strings = (v: unknown) =>
    Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : null;
  const buttons = strings(o.barButtons)?.filter(isAction);
  return {
    barStyle: barStyles.includes(o.barStyle as TitleBarStyle) ? (o.barStyle as TitleBarStyle) : d.barStyle,
    iconColor: o.iconColor === 'white' || o.iconColor === 'theme' ? o.iconColor : d.iconColor,
    barButtons: buttons ? [...new Set(buttons)] : d.barButtons,
    topShare: typeof o.topShare === 'boolean' ? o.topShare : d.topShare,
    menuHidden: strings(o.menuHidden) ?? [],
    menuOrder: strings(o.menuOrder) ?? [],
    showOtherTitle: typeof o.showOtherTitle === 'boolean' ? o.showOtherTitle : d.showOtherTitle,
  };
}

/** Every kind's layout, and the one shared by all kinds while `same` is on (`TitlePageSettings.swift`). */
export type TitlePagePrefs = {
  same: boolean;
  shared: TitlePageLayout | null;
  manga: TitlePageLayout;
  anime: TitlePageLayout;
  movies: TitlePageLayout;
  books: TitlePageLayout;
};

export const titlePageDefaults: TitlePagePrefs = {
  same: false,
  shared: null,
  manga: layoutDefaults('manga'),
  anime: layoutDefaults('anime'),
  movies: layoutDefaults('movies'),
  books: layoutDefaults('books'),
};

export function sanitizeTitlePages(input: unknown): TitlePagePrefs {
  const o = typeof input === 'object' && input !== null ? (input as Record<string, unknown>) : {};
  return {
    same: o.same === true,
    shared: o.shared ? sanitizeLayout(o.shared, 'manga') : null,
    manga: sanitizeLayout(o.manga, 'manga'),
    anime: sanitizeLayout(o.anime, 'anime'),
    movies: sanitizeLayout(o.movies, 'movies'),
    books: sanitizeLayout(o.books, 'books'),
  };
}

/** The layout a kind of page uses now. */
export function layoutFor(prefs: TitlePagePrefs, kind: TitlePageKind): TitlePageLayout {
  return prefs.same && prefs.shared ? prefs.shared : prefs[kind];
}

/** `prefs` with a kind's layout replaced (the shared one while `same` is on). */
export function withLayout(
  prefs: TitlePagePrefs,
  kind: TitlePageKind,
  layout: TitlePageLayout,
): TitlePagePrefs {
  return prefs.same ? { ...prefs, shared: layout } : { ...prefs, [kind]: layout };
}

/** Switching "Same for every type" on makes this kind's layout the shared one; off keeps the edits in this kind. */
export function withSame(prefs: TitlePagePrefs, kind: TitlePageKind, same: boolean): TitlePagePrefs {
  if (same === prefs.same) return prefs;
  if (same) return { ...prefs, same, shared: prefs[kind] };
  return { ...prefs, same, [kind]: prefs.shared ?? prefs[kind] };
}

export function resetLayout(prefs: TitlePagePrefs, kind: TitlePageKind): TitlePagePrefs {
  return withLayout(prefs, kind, layoutDefaults(kind));
}

/** What an action does for the title in front of the page; an action a page doesn't offer has no button. */
export type TitleButton = {
  label?: string;
  icon?: string;
  /** On: the button keeps the accent colour (and a filled look) whatever the icon colour is. */
  active?: boolean;
  disabled?: boolean;
  title?: string;
  onclick: (e: MouseEvent) => void;
};
