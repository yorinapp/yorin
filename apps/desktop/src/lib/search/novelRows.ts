import type { SearchHit } from './grouping';

/** One installed novel source's part of a global search. */
export type NovelSourceRow = {
  sourceId: string;
  name: string;
  state: 'loading' | 'done' | 'check' | 'error';
  hits: Extract<SearchHit, { type: 'novel' }>[];
  /** For `check`: the address that showed the check. */
  check: { host: string; url: string } | null;
  error: string | null;
  /** The order the source finished in (0 while it has not). */
  at: number;
};

/** The rows a search shows under "Books": sources with results (arrival order), those that need a check, those that failed. */
export type NovelRowsView = {
  results: NovelSourceRow[];
  checks: NovelSourceRow[];
  failed: NovelSourceRow[];
  /** Done without a hit: one collapsed "No results in: …" line. */
  empty: NovelSourceRow[];
};

export function orderNovelRows(rows: NovelSourceRow[]): NovelRowsView {
  const byArrival = (a: NovelSourceRow, b: NovelSourceRow) => a.at - b.at;
  const done = rows.filter((r) => r.state === 'done');
  return {
    results: done.filter((r) => r.hits.length).sort(byArrival),
    checks: rows.filter((r) => r.state === 'check').sort(byArrival),
    failed: rows.filter((r) => r.state === 'error').sort(byArrival),
    empty: done.filter((r) => !r.hits.length).sort(byArrival),
  };
}
