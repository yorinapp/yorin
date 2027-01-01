import type { ProviderKey, RecommendedItem } from './types';

/** Cards in either row on the title page; the full pages hold up to 300. */
export const ROW_CAP = 20;

/**
 * The full list after another page: what is on screen stays where it is (a later page can raise a title's rank), with
 * fresh details, and new titles follow in the merged order.
 */
export function appendNew<T extends { id: number }>(shown: T[], next: T[]): T[] {
  const fresh = new Map(next.map((i) => [i.id, i]));
  const have = new Set(shown.map((i) => i.id));
  return [...shown.map((i) => fresh.get(i.id) ?? i), ...next.filter((i) => !have.has(i.id))];
}

/** The small marks on a Recommended card and in the See all groups. */
export const PROVIDER_MARK: Record<ProviderKey, string> = {
  anilist: 'AL',
  mangaupdates: 'MU',
  myanimelist: 'MAL',
};

export const PROVIDER_NAME: Record<ProviderKey, string> = {
  anilist: 'AniList',
  mangaupdates: 'MangaUpdates',
  myanimelist: 'MyAnimeList',
};

export const PROVIDER_ORDER: ProviderKey[] = ['anilist', 'mangaupdates', 'myanimelist'];

/** "AL · MU · MAL". */
export function marks(providers: ProviderKey[]): string {
  return PROVIDER_ORDER.filter((p) => providers.includes(p))
    .map((p) => PROVIDER_MARK[p])
    .join(' · ');
}

/** "MangaUpdates didn't answer", "AniList and MyAnimeList didn't answer". */
export function failureNote(failed: string[]): string {
  if (failed.length === 0) return '';
  const names =
    failed.length === 1 ? failed[0]! : `${failed.slice(0, -1).join(', ')} and ${failed[failed.length - 1]}`;
  return `${names} didn't answer`;
}

/** The caption under "Recommended": the providers that answered, or what is being asked while it loads. */
export function recommendedCaption(
  phase: 'loading' | 'ready' | 'empty' | 'failed',
  items: RecommendedItem[],
  failed: string[],
): string {
  if (phase === 'loading') return 'Asking AniList, MangaUpdates, MyAnimeList…';
  const answered = PROVIDER_ORDER.filter((p) => items.some((i) => i.providers.includes(p)))
    .map((p) => PROVIDER_NAME[p])
    .filter((n) => !failed.includes(n));
  return answered.join(' · ');
}

export interface RecommendedGroups {
  /** Found by more than one provider. */
  best: RecommendedItem[];
  /** One group per provider that recommended anything, in the fixed order. */
  byProvider: { provider: ProviderKey; name: string; items: RecommendedItem[] }[];
}

/** The Recommendations page: "Best matches" first, then one group per provider (a title can sit in several). */
export function groupRecommended(items: RecommendedItem[]): RecommendedGroups {
  return {
    best: items.filter((i) => i.providers.length > 1),
    byProvider: PROVIDER_ORDER.map((provider) => ({
      provider,
      name: PROVIDER_NAME[provider],
      items: items.filter((i) => i.providers.includes(provider)),
    })).filter((g) => g.items.length > 0),
  };
}

/** What a tap on a recommendation can do; the last choice is remembered per mode. */
export type RecAction = 'open' | 'search';

const KEY = 'yorin.suggestions.action.';

export function lastAction(mode: string): RecAction {
  try {
    return localStorage.getItem(KEY + mode) === 'search' ? 'search' : 'open';
  } catch {
    return 'open';
  }
}

export function rememberAction(mode: string, action: RecAction) {
  try {
    localStorage.setItem(KEY + mode, action);
  } catch {
    // Private mode: the choice is just not remembered.
  }
}

/** A row's load state from what came back. A row with nothing and a failed provider is a failure, not empty. */
export function recommendedPhase(items: RecommendedItem[], failed: string[]): 'ready' | 'empty' | 'failed' {
  if (items.length > 0) return 'ready';
  return failed.length > 0 ? 'failed' : 'empty';
}

/** The full page of one row: `source` is Suggestions, `recommended` is Recommendations. */
export function seeAllHref(args: {
  row: 'source' | 'recommended';
  kind: 'manga' | 'anime';
  title: string;
  mangaId: number | null;
  source: { id: string; name: string } | null;
  altTitles: string[];
}): string {
  const parts = [`row=${args.row}`, `kind=${args.kind}`, `title=${encodeURIComponent(args.title)}`];
  if (args.mangaId !== null) parts.push(`manga=${args.mangaId}`);
  if (args.source) parts.push(`source=${encodeURIComponent(`${args.source.id}|${args.source.name}`)}`);
  for (const a of args.altTitles) parts.push(`alt=${encodeURIComponent(a)}`);
  return `/suggestions?${parts.join('&')}`;
}

const norm = (t: string) =>
  t
    .toLowerCase()
    .replace(/['\u2019]/g, '')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();

/** The one result whose title equals the recommendation's (normalised); none or several is not confident. */
export function confidentMatch<T extends { title: string }>(title: string, results: T[]): T | null {
  const want = norm(title);
  if (!want) return null;
  const hits = results.filter((r) => norm(r.title) === want);
  return hits.length === 1 ? hits[0]! : null;
}
