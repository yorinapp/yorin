/**
 * Details from catalogs on the title page (`docs/NOVELS_PLAN.md`, "Details from catalogs"): how the page fills its
 * gaps from the catalog and what the Details block says. Pinned by `contracts/fixtures/novels/details/fill-cases.json`.
 * The entry's own fields are never overwritten; the catalog only fills what is missing.
 */
import type { NovelDetails } from './api';

/** An entry description shorter than this (trimmed) gives way to a longer catalog one. */
export const SHORT_DESCRIPTION = 60;
export const MAX_GENRES = 8;

export interface EntryFields {
  description: string | null;
  genres: string[];
  coverUrl: string | null;
}

export interface Merged {
  description: string | null;
  descriptionFrom: 'entry' | 'catalog' | null;
  genres: string[];
  genresFrom: 'entry' | 'catalog' | null;
  coverUrl: string | null;
  coverFrom: 'entry' | 'catalog' | null;
  /** Shown when the entry's cover fails to load. */
  coverFallback: string | null;
  rows: { label: string; value: string }[];
  stars: { full: number; half: boolean } | null;
  source: string | null;
  sourceUrl: string | null;
}

/** The rating rounded to the nearest half star. */
export function starsOf(rating: number | null | undefined): { full: number; half: boolean } | null {
  if (rating == null || !(rating > 0)) return null;
  const halves = Math.round(Math.min(5, rating) * 2);
  return { full: Math.floor(halves / 2), half: halves % 2 === 1 };
}

const count = (n: number) => n.toLocaleString('en-US');

export function seriesLine(s: { name: string; position: number | null }): string {
  return s.position == null ? `${s.name} series` : `Book ${s.position} of ${s.name}`;
}

export function detailRows(d: NovelDetails): { label: string; value: string }[] {
  const rows: { label: string; value: string }[] = [];
  if (d.rating != null && d.rating > 0) {
    const n = d.ratingCount;
    rows.push({
      label: 'Rating',
      value: `${d.rating.toFixed(1)}${n ? ` · ${count(n)} ${n === 1 ? 'rating' : 'ratings'}` : ''}`,
    });
  }
  if (d.pages) rows.push({ label: 'Pages', value: String(d.pages) });
  if (d.year) rows.push({ label: 'First published', value: String(d.year) });
  if (d.publisher) rows.push({ label: 'Publisher', value: d.publisher });
  if (d.series) rows.push({ label: 'Series', value: seriesLine(d.series) });
  if (d.isbn) rows.push({ label: 'ISBN', value: d.isbn });
  return rows;
}

export function mergeDetails(entry: EntryFields, d: NovelDetails | null): Merged {
  const own = entry.description?.trim() ?? '';
  const theirs = d?.description?.trim() ?? '';
  let description: string | null = own || null;
  let descriptionFrom: Merged['descriptionFrom'] = own ? 'entry' : null;
  if (theirs && own.length < SHORT_DESCRIPTION && theirs.length > own.length) {
    description = theirs;
    descriptionFrom = 'catalog';
  }
  const hasGenres = entry.genres.length > 0;
  const genres = hasGenres ? entry.genres : (d?.genres ?? []).slice(0, MAX_GENRES);
  const cover = entry.coverUrl || null;
  const theirCover = d?.coverUrl || null;
  return {
    description,
    descriptionFrom,
    genres,
    genresFrom: genres.length ? (hasGenres ? 'entry' : 'catalog') : null,
    coverUrl: cover ?? theirCover,
    coverFrom: cover ? 'entry' : theirCover ? 'catalog' : null,
    coverFallback: cover ? theirCover : null,
    rows: d ? detailRows(d) : [],
    stars: d ? starsOf(d.rating) : null,
    source: d ? `From ${d.catalogName}` : null,
    sourceUrl: d?.linkUrl ?? null,
  };
}

export type CoverMode = 'source' | 'catalog';
export type CoverShown = 'entry' | 'catalog' | 'placeholder';

/**
 * Which cover a novel shows (`cover-cases.json`). `source` (default): the plugin's, the catalog's only when the
 * plugin's is missing or failed to load. `catalog` (Catalog first): the matched catalog cover, else the plugin's.
 */
export function pickCover(
  mode: CoverMode,
  entry: 'ok' | 'missing' | 'failed',
  catalog: 'match' | 'matchFailed' | 'none' | 'pending',
): CoverShown {
  if (mode === 'catalog') {
    if (catalog === 'match') return 'catalog';
    return entry === 'ok' ? 'entry' : 'placeholder';
  }
  if (entry === 'ok') return 'entry';
  return catalog === 'match' ? 'catalog' : 'placeholder';
}
