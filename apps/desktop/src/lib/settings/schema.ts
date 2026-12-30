import type { PaletteId } from '$lib/ds/tokens/palettes.ts';
import { palettes } from '$lib/ds/tokens/palettes.ts';
import type { ModeId } from '$lib/ds/tokens/tokens.ts';
import { readerDefaults, sanitizeReaderPrefs, type ReaderPrefs } from '$lib/reader/prefs.ts';
import { isUpdatesGrouping, type UpdatesGrouping } from '$lib/manga/updateGrouping.ts';
import {
  sanitizeSuggestionsPrefs,
  suggestionsDefaults,
  type SuggestionsPrefs,
} from '$lib/suggestions/prefs.ts';
import { libraryDefaults, sanitizeLibraryPrefs, type LibraryPrefs } from '$lib/manga/library.ts';
import { personalDefaults, sanitizePersonal, type PersonalData } from '$lib/manga/personal.ts';
import { habitDefaults, sanitizeHabits, type HabitPrefs } from '$lib/stats/prefs.ts';
import { playerDefaults, sanitizePlayerPrefs, type PlayerPrefs } from '$lib/player/prefs.ts';
import { isCategoryLayout, type CategoryLayout } from '$lib/library/layout.ts';
import {
  sanitizeVideoLibrary,
  videoLibraryDefaults,
  type VideoLibraryPrefs,
} from '$lib/media/library-view.ts';
import { novelDefaults, sanitizeNovelPrefs, type NovelPrefs } from '$lib/novels/prefs.ts';
import { layoutDefaults, sanitizeLayout, type LayoutPrefs } from './layout.ts';
import { sanitizeTitlePages, titlePageDefaults, type TitlePagePrefs } from '$lib/titlepage/layout.ts';

/** Every persisted setting, with its default. Add a key here and it is typed, validated and persisted. */
export type Settings = {
  /** Bumped when a migration is needed. */
  version: 1;
  themeMode: 'system' | 'light' | 'dark';
  lightPalette: PaletteId;
  darkPalette: PaletteId;
  /** Pure black backgrounds in dark mode (OLED), as the iOS AMOLED switch. */
  pureBlack: boolean;
  /** Root font scale, 0.9…1.3. */
  textScale: number;
  /**
   * Settings › Appearance › Motion: page transitions, lifts and sliding highlights. Off, the app moves as little as
   * possible (as when the system asks for reduced motion, which is always respected). Replaces `reduceMotion`.
   */
  motion: boolean;
  /** Settings › Appearance › Blur behind panels: frosted glass on the top bar and over artwork. */
  blur: boolean;
  /** Settings › Appearance › Logo in the sidebar: off keeps the top row to the window buttons and the toggle. */
  sidebarLogo: boolean;
  /** Settings › Appearance › Backdrop blur: how much a title page's background art is blurred, in px (0 = sharp). */
  backdropBlur: number;
  /** Settings › Appearance › Fine-tuning: corner roundness. */
  corners: 'square' | 'default' | 'round';
  /** Accent glow under hovered covers and the active section. */
  glow: 'off' | 'subtle' | 'strong';
  /** How fast transitions and hovers run. */
  animSpeed: 'relaxed' | 'normal' | 'snappy';
  /** Covers lift on hover, or stay still. */
  coverHover: 'lift' | 'still';
  /** The interface font: Outfit (Yorin's) or the system font. */
  uiFont: 'outfit' | 'system';
  /** How see-through the frosted panels are. */
  glass: 'clear' | 'default' | 'solid';
  /** Settings › Appearance › Sections layout: the Manga / Anime / Movies & TV tiles in one row, or as a list. */
  sectionsLayout: 'horizontal' | 'vertical';
  /** Settings › Appearance › Sections style: the flat bar (as before the redesign) or coloured tiles. */
  sectionsStyle: 'flat' | 'tiles';
  /** Settings › Appearance › Section counts: titles per library next to each section (auto = in the vertical layout). */
  sectionCounts: 'auto' | 'always' | 'never';
  /** Translucent sidebar (macOS vibrancy / Windows Mica) when the OS supports it. */
  translucency: boolean;
  /**
   * AniList's English title instead of the romaji one on AniList cards (Discover, Home, airing), when it has one
   * (iOS "English titles in More like this", `details.moreLikeThisEnglishTitles`). Off by default, as on iOS.
   */
  englishTitles: boolean;
  /** Source languages › Show every language: the language filter is off. Synced with the phones by their own key. */
  showEveryLanguage: boolean;
  /** Source languages, in your order; empty until chosen. Synced with the phones as `source_languages`. */
  sourceLanguages: string[];
  enabledModes: Record<ModeId, boolean>;
  mode: ModeId;
  language: 'system' | 'en';
  density: 'comfortable' | 'cozy' | 'compact';
  sidebarCollapsed: boolean;
  updateChannel: 'stable' | 'beta' | 'test';
  checkUpdates: boolean;
  /** Settings › General › Install updates automatically: download in the background; installed on the next restart. */
  autoUpdate: boolean;
  onboarded: boolean;
  /** The last release whose What's new was shown. */
  seenRelease: string;
  /** Manga reader preferences (`$lib/reader/prefs.ts`), sanitised field by field. */
  reader: ReaderPrefs;
  /** Manga library display, sort and filters (`$lib/manga/library.ts`), sanitised field by field. */
  library: LibraryPrefs;
  /**
   * The Anime and Movies & TV libraries' source filter (`$lib/media/library-sources.ts`): `all`, `addons`, or a
   * server's or shared folder's source id. Shown only while servers exist; a removed server reads as `all`.
   */
  librarySource: { anime: string; movies: string };
  /** The Anime and Movies & TV libraries' display, sort, smart categories (`$lib/media/library-view.ts`). */
  videoLibrary: { anime: VideoLibraryPrefs; movies: VideoLibraryPrefs };
  /** Settings › Library › Category layout, for all three libraries (`$lib/library/layout.ts`). */
  categoryLayout: CategoryLayout;
  /**
   * Categories switched off with "Show in library", per library, by key (`0` Default, `all` All, a category id).
   * Smart categories keep their own `hidden`.
   */
  hiddenCategories: { manga: string[]; anime: string[]; movies: string[]; novels: string[] };
  /** Player: autoplay, auto-skip, incognito (`$lib/player/prefs.ts`). */
  player: PlayerPrefs;
  /** A series' seasons as poster cards (Nuvio) or plain text tabs; the toggle beside them remembers it. */
  seasonStyle: 'cards' | 'tabs';
  /** Which quick filters, Library panels and Home rows show, and their order (`./layout.ts`). */
  layout: LayoutPrefs;
  /** Settings › Appearance › Title pages: each kind's button bar, top right and ⋯ menu (`$lib/titlepage/layout.ts`). */
  titlePages: TitlePagePrefs;
  /** Source migration: the sources to search, enabled ones in order as "id/id/id" (iOS `migrationSources`). */
  migrationSources: string;
  /** Source migration: what to carry over, a bitmask (1 chapters, 2 categories, 4 tracking; iOS `migrate_flags`). */
  migrateFlags: number;
  /** Batch migration: Migrate (the old entries leave the library) rather than Copy (iOS `migrate_replace`). */
  migrateReplace: boolean;
  /** The novel reader's look (`$lib/novels/prefs.ts`), sanitised field by field. */
  novels: NovelPrefs;
  /** Updates › Group chapters (iOS/Android `group_chapters_updates_type`): By series, By week, By day, Never. */
  groupChaptersUpdates: UpdatesGrouping;
  /** Updates › Collapse grouped chapters (`collapse_grouped_updates`): the rest of a group folds under its row. */
  collapseGroupedUpdates: boolean;
  /** Scores, notes, the binge queue and top lists (`$lib/manga/personal.ts`), sanitised field by field. */
  personal: PersonalData;
  /** Reading habits: daily goal, plan, lock and days met (`$lib/stats/prefs.ts`); synced under the phones' keys. */
  habits: HabitPrefs;
  /** Settings › Library › Suggestions: the section, its two rows and whether it is folded (device-only). */
  suggestions: SuggestionsPrefs;
};

export const defaults: Settings = {
  version: 1,
  themeMode: 'system',
  lightPalette: 'yorin',
  darkPalette: 'yorin',
  pureBlack: false,
  textScale: 1,
  motion: true,
  blur: true,
  sidebarLogo: false,
  backdropBlur: 0,
  corners: 'default',
  glow: 'subtle',
  animSpeed: 'normal',
  coverHover: 'lift',
  uiFont: 'outfit',
  glass: 'default',
  sectionsLayout: 'horizontal',
  sectionsStyle: 'flat',
  sectionCounts: 'auto',
  translucency: true,
  englishTitles: false,
  showEveryLanguage: false,
  sourceLanguages: [],
  enabledModes: { manga: true, anime: true, movies: true, novels: false },
  mode: 'manga',
  language: 'system',
  density: 'comfortable',
  sidebarCollapsed: false,
  updateChannel: 'test',
  checkUpdates: true,
  autoUpdate: true,
  onboarded: false,
  seenRelease: '',
  reader: readerDefaults,
  library: libraryDefaults,
  librarySource: { anime: 'all', movies: 'all' },
  videoLibrary: { anime: videoLibraryDefaults, movies: videoLibraryDefaults },
  categoryLayout: 'tabs',
  hiddenCategories: { manga: [], anime: [], movies: [], novels: [] },
  player: playerDefaults,
  seasonStyle: 'cards',
  layout: layoutDefaults,
  titlePages: titlePageDefaults,
  migrationSources: '',
  migrateFlags: 0b111,
  migrateReplace: true,
  novels: novelDefaults,
  groupChaptersUpdates: 'ByDay',
  collapseGroupedUpdates: true,
  personal: personalDefaults,
  habits: habitDefaults,
  suggestions: suggestionsDefaults,
};

const oneOf =
  <T extends string>(...values: T[]) =>
  (v: unknown): v is T =>
    typeof v === 'string' && (values as string[]).includes(v);
const isBool = (v: unknown): v is boolean => typeof v === 'boolean';
const paletteIds = palettes.map((p) => p.id);
const isPalette = (v: unknown): v is PaletteId =>
  typeof v === 'string' && (paletteIds as string[]).includes(v);
const isMode = oneOf<ModeId>('manga', 'anime', 'movies', 'novels');

const validators: { [K in keyof Settings]: (v: unknown) => boolean } = {
  version: (v) => v === 1,
  themeMode: oneOf('system', 'light', 'dark'),
  lightPalette: isPalette,
  darkPalette: isPalette,
  pureBlack: isBool,
  textScale: (v) => typeof v === 'number' && v >= 0.9 && v <= 1.3,
  motion: isBool,
  blur: isBool,
  sidebarLogo: isBool,
  backdropBlur: (v) => typeof v === 'number' && v >= 0 && v <= 40,
  corners: oneOf('square', 'default', 'round'),
  glow: oneOf('off', 'subtle', 'strong'),
  animSpeed: oneOf('relaxed', 'normal', 'snappy'),
  coverHover: oneOf('lift', 'still'),
  uiFont: oneOf('outfit', 'system'),
  glass: oneOf('clear', 'default', 'solid'),
  sectionsLayout: oneOf('horizontal', 'vertical'),
  sectionsStyle: oneOf('flat', 'tiles'),
  sectionCounts: oneOf('auto', 'always', 'never'),
  translucency: isBool,
  englishTitles: isBool,
  showEveryLanguage: isBool,
  sourceLanguages: (v) => Array.isArray(v) && v.every((x) => typeof x === 'string'),
  enabledModes: (v) =>
    typeof v === 'object' &&
    v !== null &&
    (['manga', 'anime', 'movies'] as const).every((m) => isBool((v as Record<string, unknown>)[m])) &&
    // `novels` came later: a stored value without it keeps the rest and reads as off.
    ['undefined', 'boolean'].includes(typeof (v as Record<string, unknown>).novels) &&
    Object.values(v as Record<string, boolean>).some(Boolean),
  mode: isMode,
  language: oneOf('system', 'en'),
  density: oneOf('comfortable', 'cozy', 'compact'),
  sidebarCollapsed: isBool,
  updateChannel: oneOf('stable', 'beta', 'test'),
  checkUpdates: isBool,
  autoUpdate: isBool,
  onboarded: isBool,
  seenRelease: (v) => typeof v === 'string',
  reader: (v) => typeof v === 'object' && v !== null,
  library: (v) => typeof v === 'object' && v !== null,
  librarySource: (v) =>
    typeof v === 'object' &&
    v !== null &&
    typeof (v as Record<string, unknown>).anime === 'string' &&
    typeof (v as Record<string, unknown>).movies === 'string',
  videoLibrary: (v) => typeof v === 'object' && v !== null,
  categoryLayout: isCategoryLayout,
  hiddenCategories: (v) => typeof v === 'object' && v !== null,
  player: (v) => typeof v === 'object' && v !== null,
  seasonStyle: oneOf('cards', 'tabs'),
  layout: (v) => typeof v === 'object' && v !== null,
  titlePages: (v) => typeof v === 'object' && v !== null,
  migrationSources: (v) => typeof v === 'string' && /^(-?\d+(\/-?\d+)*)?$/.test(v),
  migrateFlags: (v) => typeof v === 'number' && Number.isInteger(v) && v >= 0 && v <= 0b111,
  migrateReplace: isBool,
  novels: (v) => typeof v === 'object' && v !== null,
  groupChaptersUpdates: isUpdatesGrouping,
  collapseGroupedUpdates: isBool,
  personal: (v) => typeof v === 'object' && v !== null,
  habits: (v) => typeof v === 'object' && v !== null,
  suggestions: (v) => typeof v === 'object' && v !== null,
};

/** Keeps each stored value that validates and falls back to the default for the rest. */
export function sanitize(raw: unknown): Settings {
  const out: Settings = structuredClone(defaults);
  if (typeof raw !== 'object' || raw === null) return out;
  const input = raw as Record<string, unknown>;
  for (const key of Object.keys(defaults) as (keyof Settings)[]) {
    if (key in input && validators[key](input[key])) {
      (out as Record<string, unknown>)[key] = structuredClone(input[key]);
    }
  }
  // Before the Motion switch: "Reduce motion: Always" means motion off.
  if (!('motion' in input) && input.reduceMotion === 'on') out.motion = false;
  out.reader = sanitizeReaderPrefs(input.reader);
  out.library = sanitizeLibraryPrefs(input.library);
  out.suggestions = sanitizeSuggestionsPrefs(input.suggestions);
  out.player = sanitizePlayerPrefs(input.player);
  out.layout = sanitizeLayout(input.layout);
  out.titlePages = sanitizeTitlePages(input.titlePages);
  const video = (input.videoLibrary ?? {}) as Record<string, unknown>;
  out.videoLibrary = {
    anime: sanitizeVideoLibrary(video.anime),
    movies: sanitizeVideoLibrary(video.movies),
  };
  const hidden = (input.hiddenCategories ?? {}) as Record<string, unknown>;
  const keys = (v: unknown) => (Array.isArray(v) ? v.filter((k): k is string => typeof k === 'string') : []);
  out.hiddenCategories = {
    manga: keys(hidden.manga),
    anime: keys(hidden.anime),
    movies: keys(hidden.movies),
    novels: keys(hidden.novels),
  };
  out.enabledModes = { ...defaults.enabledModes, ...out.enabledModes };
  out.novels = sanitizeNovelPrefs(input.novels);
  out.personal = sanitizePersonal(input.personal);
  out.habits = sanitizeHabits(input.habits);
  if (!out.enabledModes[out.mode]) {
    out.mode = (Object.keys(out.enabledModes) as ModeId[]).find((m) => out.enabledModes[m]) ?? 'manga';
  }
  return out;
}
