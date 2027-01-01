import type { DiscoverCard } from './types';

/** The See all page of a Home or Discover row (`docs/see-all.md`). */
export function seeAllHref(row: string, mode: string, from: 'discover' | 'home' = 'discover'): string {
  const home = from === 'home' ? '&from=home' : '';
  return `/discover/all?row=${encodeURIComponent(row)}&mode=${mode}${home}`;
}

/** The same title twice (pages shift while you scroll) is dropped by this. */
export function cardKey(c: DiscoverCard): string {
  return c.card ? c.card.url : `${c.url}|${c.title}`;
}
