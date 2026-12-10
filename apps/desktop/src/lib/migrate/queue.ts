/**
 * The batch's state, apart from the network (iOS `BatchMigrationQueue`): one item per series, what its search found,
 * whether the user skipped it, and how its migration went. The functions change the items in place, so the model
 * can keep them in reactive state.
 */
import type { ChapterSummary } from './logic';

/** A library series being migrated. */
export type Series = {
  id: number;
  sourceId: string;
  title: string;
  thumbnailUrl: string | null;
  /** Chapters in the library, for the row. */
  chapters?: number;
};

/** A match for one series: the target manga (already in the database), its source and, once counted, its chapters. */
export type Candidate = {
  id: number;
  title: string;
  thumbnailUrl: string | null;
  sourceId: string;
  sourceName: string;
  chapters: ChapterSummary | null;
};

export type SearchState = 'waiting' | 'searching' | 'found' | 'notFound';
export type Outcome = 'pending' | 'migrating' | 'migrated' | 'failed';

export type Item = {
  series: Series;
  search: SearchState;
  /** Set while `search` is `found`. */
  candidate: Candidate | null;
  skipped: boolean;
  outcome: Outcome;
  /** Why the last migration failed. */
  error: string | null;
};

export type Summary = { migrated: number; skipped: number; failed: number };

/** One item per series, duplicates (same id) dropped. */
export function createItems(series: Series[]): Item[] {
  const seen = new Set<number>();
  return series
    .filter((s) => (seen.has(s.id) ? false : (seen.add(s.id), true)))
    .map((series) => ({
      series,
      search: 'waiting',
      candidate: null,
      skipped: false,
      outcome: 'pending',
      error: null,
    }));
}

export const find = (items: Item[], id: number) => items.find((i) => i.series.id === id);

/** Matched, not skipped, and not migrated yet. */
export const isReady = (i: Item) => i.search === 'found' && !i.skipped && i.outcome !== 'migrated';

/** Series whose search has finished. */
export const searchedCount = (items: Item[]) =>
  items.filter((i) => i.search !== 'waiting' && i.search !== 'searching').length;
export const foundCount = (items: Item[]) => items.filter((i) => i.search === 'found').length;
export const isSearching = (items: Item[]) =>
  items.some((i) => i.search === 'waiting' || i.search === 'searching');
/** What "Migrate all" works through. */
export const ready = (items: Item[]) => items.filter(isReady);

/** Once a run is over: what went over, what was left out (skipped or no match), what failed. */
export function summarize(items: Item[]): Summary {
  const s: Summary = { migrated: 0, skipped: 0, failed: 0 };
  for (const i of items) {
    if (i.outcome === 'migrated') s.migrated++;
    else if (i.outcome === 'failed') s.failed++;
    else s.skipped++;
  }
  return s;
}

export const failedIds = (items: Item[]) =>
  items.filter((i) => i.outcome === 'failed').map((i) => i.series.id);

/** The next series waiting for its search, marked as searching. */
export function startNextSearch(items: Item[]): Item | null {
  const item = items.find((i) => i.search === 'waiting');
  if (!item) return null;
  item.search = 'searching';
  return item;
}

export function setResult(items: Item[], id: number, candidate: Candidate | null) {
  const item = find(items, id);
  if (!item) return;
  item.search = candidate ? 'found' : 'notFound';
  item.candidate = candidate;
}

/** A match the user picked by hand; it un-skips the series. */
export function choose(items: Item[], id: number, candidate: Candidate) {
  const item = find(items, id);
  if (!item) return;
  item.search = 'found';
  item.candidate = candidate;
  item.skipped = false;
  if (item.outcome === 'failed') {
    item.outcome = 'pending';
    item.error = null;
  }
}

/** Only for the match that was counted: a slow count for a replaced match is dropped. */
export function setChapters(items: Item[], id: number, candidateId: number, chapters: ChapterSummary | null) {
  const item = find(items, id);
  if (item?.candidate && item.candidate.id === candidateId) item.candidate.chapters = chapters;
}

export function setSkipped(items: Item[], id: number, skipped: boolean) {
  const item = find(items, id);
  if (item) item.skipped = skipped;
}

/** Searches still waiting go back to "no match" (Stop searching). */
export function stopSearching(items: Item[]) {
  for (const i of items) {
    if (i.search === 'waiting' || i.search === 'searching') {
      i.search = 'notFound';
      i.candidate = null;
    }
  }
}

export function setOutcome(items: Item[], id: number, outcome: Outcome, error: string | null = null) {
  const item = find(items, id);
  if (!item) return;
  item.outcome = outcome;
  item.error = outcome === 'failed' ? error : null;
}

/** Migrations interrupted by Cancel go back to pending. */
export function resetInterrupted(items: Item[]) {
  for (const i of items) if (i.outcome === 'migrating') i.outcome = 'pending';
}

/** Failed series become pending again, ready for another "Migrate all". */
export function retryFailed(items: Item[]) {
  for (const i of items) {
    if (i.outcome === 'failed') {
      i.outcome = 'pending';
      i.error = null;
    }
  }
}
