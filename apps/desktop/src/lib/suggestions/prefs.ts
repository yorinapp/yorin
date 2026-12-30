/**
 * Settings › Library › Suggestions (`docs/suggestions.md`): the section's switch, one switch per row and whether the
 * section is folded. Device-only (not in backups or folder sync), like the other title page preferences.
 */
export interface SuggestionsPrefs {
  /** The Suggestions section on a title page; on by default. */
  enabled: boolean;
  /** The "From <source>" row; a row that is off is neither shown nor loaded. */
  fromSource: boolean;
  /** The "Recommended" row (AniList, MangaUpdates, MyAnimeList). */
  recommended: boolean;
  /** The section is folded; remembered for every series. */
  collapsed: boolean;
}

export const suggestionsDefaults: SuggestionsPrefs = {
  enabled: true,
  fromSource: true,
  recommended: true,
  collapsed: false,
};

export function sanitizeSuggestionsPrefs(raw: unknown): SuggestionsPrefs {
  const r = typeof raw === 'object' && raw !== null ? (raw as Record<string, unknown>) : {};
  const bool = (key: keyof SuggestionsPrefs) =>
    typeof r[key] === 'boolean' ? (r[key] as boolean) : suggestionsDefaults[key];
  return {
    enabled: bool('enabled'),
    fromSource: bool('fromSource'),
    recommended: bool('recommended'),
    collapsed: bool('collapsed'),
  };
}

/** Which rows show: none when the main switch is off or both rows are, as if the section were not there. */
export function visibleRows(
  p: SuggestionsPrefs,
  hasSource: boolean,
): { source: boolean; recommended: boolean } {
  const on = p.enabled;
  const source = on && p.fromSource && hasSource;
  const recommended = on && p.recommended;
  return { source, recommended };
}
