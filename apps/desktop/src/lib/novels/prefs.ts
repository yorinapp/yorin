/**
 * The novel reader's look: the `novels` group of the settings store (synced as `desktop.novels`). The keys, ranges and
 * steps are the shared reader's model (`shared/novel-reader/src/settings.ts`, golden cases in
 * `contracts/fixtures/novels/reader/settings-cases.json`), reused as it is so that the desktop cannot drift from the
 * other apps; the Rust side (`yorin_novel::reader_prefs`) validates backups with the same rules. Pure, so the settings
 * schema can import it.
 */
import {
  DEFAULT_SETTINGS,
  DEFAULT_STORED,
  MAX_PROFILES,
  THEMES,
  contrastRatio,
  ensureContrast,
  effectiveTheme as readerTheme,
  normalizeProfiles,
  normalizeSettings,
  storedSettings,
  type Profile,
  type StoredSettings,
  type ThemeName,
} from './readerModel';

export type { Profile, StoredSettings, ThemeName };
export { MAX_PROFILES, contrastRatio, ensureContrast };

export type NovelTheme = ThemeName;
export type NovelFont = StoredSettings['font'];

/** Every stored key (`novels.<key>` in a backup) and the named profiles. */
export type NovelPrefs = StoredSettings & { profiles: Profile[] };

export const novelDefaults: NovelPrefs = { ...DEFAULT_STORED, followSystem: true, profiles: [] };

export const novelRanges = {
  fontSize: [12, 40],
  fontWeight: [300, 700],
  lineSpacing: [1, 2.5],
  paragraphSpacing: [0, 2],
  paragraphIndent: [0, 3],
  letterSpacing: [-0.05, 0.2],
  wordSpacing: [0, 0.5],
  marginH: [0, 160],
  marginV: [0, 120],
  maxWidth: [40, 120],
  dim: [0, 60],
  autoScroll: [0, 10],
  autoPageSeconds: [5, 120],
  ttsRate: [0.5, 2],
} as const;

/** The keys a profile (and "Reset this section") covers, by sheet section. */
export const novelSections = {
  text: [
    'font',
    'customFontName',
    'fontSize',
    'fontWeight',
    'lineSpacing',
    'paragraphSpacing',
    'paragraphIndent',
    'letterSpacing',
    'wordSpacing',
    'align',
    'hyphenate',
  ],
  page: ['marginH', 'marginV', 'maxWidth', 'columns', 'mode'],
  turning: ['pageTurn', 'pageTurnSpeed', 'tapZones', 'tapGrid', 'invertTaps'],
  status: [
    'showHeader',
    'showFooter',
    'headerLeft',
    'headerCentre',
    'headerRight',
    'footerLeft',
    'footerCentre',
    'footerRight',
  ],
  colours: ['theme', 'customBg', 'customFg', 'customLink', 'dim', 'followSystem', 'dayTheme', 'nightTheme'],
  content: ['images', 'publisherStyles', 'chapterTitle', 'dropCap', 'smartQuotes'],
  reading: [
    'status',
    'clock',
    'battery',
    'header',
    'volumeKeys',
    'keepAwake',
    'autoScroll',
    'autoPageSeconds',
    'ttsRate',
    'ttsVoice',
  ],
} as const satisfies Record<string, readonly (keyof StoredSettings)[]>;
export type NovelSection = keyof typeof novelSections;

/** The four reading themes plus Custom's colours (`docs/NOVELS_PLAN.md`: all pass 4.5:1). A book's paper is fixed. */
export const novelThemes: { id: Exclude<NovelTheme, 'custom'>; name: string; bg: string; ink: string }[] = [
  { id: 'paper', name: 'Paper', bg: THEMES.paper.bg, ink: THEMES.paper.fg },
  { id: 'sepia', name: 'Sepia', bg: THEMES.sepia.bg, ink: THEMES.sepia.fg },
  { id: 'night', name: 'Night', bg: THEMES.night.bg, ink: THEMES.night.fg },
  { id: 'black', name: 'Black', bg: THEMES.black.bg, ink: THEMES.black.fg },
];

export const novelFonts: { id: NovelFont; name: string }[] = [
  { id: 'newsreader', name: 'Newsreader' },
  { id: 'atkinson', name: 'Atkinson Hyperlegible' },
  { id: 'system-serif', name: 'System serif' },
  { id: 'system-sans', name: 'System sans' },
  { id: 'custom', name: 'My font…' },
];

const base = { ...DEFAULT_SETTINGS, followSystem: true };

/** Any stored value (older builds kept `justify` and `margin`) as valid prefs, field by field. */
export function sanitizeNovelPrefs(raw: unknown): NovelPrefs {
  const r = typeof raw === 'object' && raw !== null ? (raw as Record<string, unknown>) : {};
  return { ...storedSettings(normalizeSettings(r, base)), profiles: normalizeProfiles(r.profiles) };
}

/** `patch` (untrusted, partial) merged over `prev` by the contract's rules; the profiles stay. */
export function applyNovelPrefs(prev: NovelPrefs, patch: unknown): NovelPrefs {
  const { profiles, ...rest } = prev;
  return { ...storedSettings(normalizeSettings(patch, { ...DEFAULT_SETTINGS, ...rest })), profiles };
}

/** The theme to show: with Follow system, the day or night theme by `dark`; otherwise the chosen one. */
export function effectiveTheme(p: NovelPrefs, dark: boolean): NovelTheme {
  return readerTheme({ ...base, ...p }, dark);
}

/** Background, text and link colours of a theme; Custom's text is kept at 4.5:1 as the reader does. */
export function themeColours(p: NovelPrefs, theme: NovelTheme): { bg: string; fg: string; link: string } {
  if (theme === 'custom') {
    return {
      bg: p.customBg,
      fg: ensureContrast(p.customFg, p.customBg),
      link: ensureContrast(p.customLink, p.customBg),
    };
  }
  const t = THEMES[theme];
  return { bg: t.bg, fg: t.fg, link: t.fg };
}

/** Whether a custom text or link colour is below 4.5:1 and so is adjusted when shown. */
export function lowContrast(fg: string, bg: string): boolean {
  return contrastRatio(fg, bg) < 4.5;
}

/** The profile's settings as a patch for the prefs. */
export function profilePatch(p: Profile): Partial<NovelPrefs> {
  return { ...p.settings };
}

/** A new profile from the current look (name made unique and short; none when five exist). */
export function addProfile(p: NovelPrefs, name: string): Profile[] | null {
  const next = normalizeProfiles([
    ...p.profiles,
    { name, settings: storedSettings(normalizeSettings(p, base)) },
  ]);
  return next.length > p.profiles.length ? next : null;
}

/** The defaults of one section (not the profiles, not the font file name unless the section has it). */
export function sectionDefaults(section: NovelSection): Partial<NovelPrefs> {
  const out: Record<string, unknown> = {};
  for (const k of novelSections[section]) out[k] = novelDefaults[k];
  return out as Partial<NovelPrefs>;
}
