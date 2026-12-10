/**
 * Runs a batch (iOS `BatchMigrationModel`): the searches (a few series at a time, each going through the target
 * sources in order and taking the first good title match) and then the migrations. The network and the database
 * come in as services, so the flow is tested without either.
 */
import type { MangaCard, SourceInfo } from '$lib/api/types';
import type { ChapterSummary } from './logic';
import { bestMatch } from './logic';
import * as q from './queue';
import type { Candidate, Item, Series } from './queue';

export type BatchServices = {
  /** A source's first page of results for a query (stored as titles, so each has an id). */
  search: (source: SourceInfo, query: string) => Promise<MangaCard[]>;
  /** A match's chapters, for the row; null when they can't be counted. */
  chapters: (mangaId: number) => Promise<ChapterSummary | null>;
  /** Migrates one series onto its match. */
  migrate: (series: Series, candidate: Candidate) => Promise<void>;
};

export type Phase = 'matching' | 'migrating' | 'finished';

/** Series searched at once. */
export const SEARCH_CONCURRENCY = 3;
/** Series migrated at once (each fetches the match's details and chapters). */
export const MIGRATE_CONCURRENCY = 2;

const message = (e: unknown) =>
  typeof e === 'object' && e !== null && 'message' in e
    ? String((e as { message: unknown }).message)
    : String(e);

export class BatchModel {
  items = $state<Item[]>([]);
  phase = $state<Phase>('matching');
  /** Migrations finished in the current run, for the progress bar. */
  migratedInRun = $state(0);
  runTotal = $state(0);
  cancelled = $state(false);
  readonly sources: SourceInfo[];
  #services: BatchServices;
  #stopped = false;
  #searching: Promise<void> | null = null;
  #migrating: Promise<void> | null = null;

  constructor(series: Series[], sources: SourceInfo[], services: BatchServices) {
    this.items = q.createItems(series);
    this.sources = sources;
    this.#services = services;
  }

  get total() {
    return this.items.length;
  }
  get searched() {
    return q.searchedCount(this.items);
  }
  get found() {
    return q.foundCount(this.items);
  }
  get searching() {
    return q.isSearching(this.items);
  }
  get ready() {
    return q.ready(this.items);
  }
  get summary() {
    return q.summarize(this.items);
  }

  // MARK: searching

  /** Searches every waiting series, `concurrency` at a time. Resolves when all are searched or it is stopped. */
  startSearching(concurrency = SEARCH_CONCURRENCY): Promise<void> {
    this.#stopped = false;
    this.#searching ??= (async () => {
      const worker = async () => {
        for (;;) {
          if (this.#stopped) return;
          const next = q.startNextSearch(this.items);
          if (!next) return;
          await this.#search(next.series);
        }
      };
      await Promise.all(Array.from({ length: Math.max(1, concurrency) }, worker));
    })().finally(() => (this.#searching = null));
    return this.#searching;
  }

  stopSearching() {
    this.#stopped = true;
    q.stopSearching(this.items);
  }

  async #search(series: Series) {
    const candidate = await this.findMatch(series);
    // Stopped meanwhile: the item went back to "no match" and stays there.
    if (q.find(this.items, series.id)?.search !== 'searching') return;
    q.setResult(this.items, series.id, candidate);
    if (candidate) {
      const chapters = await this.#services.chapters(candidate.id).catch(() => null);
      q.setChapters(this.items, series.id, candidate.id, chapters);
    }
  }

  /** The first source, in priority order, with a result whose title matches well enough. */
  async findMatch(series: Series): Promise<Candidate | null> {
    for (const source of this.sources) {
      if (source.id === series.sourceId) continue;
      if (this.#stopped) return null;
      let results: MangaCard[];
      try {
        results = await this.#services.search(source, series.title);
      } catch {
        continue;
      }
      const best = bestMatch(series.title, results, (r) => r.title);
      if (best) {
        return {
          id: best.id,
          title: best.title,
          thumbnailUrl: best.thumbnailUrl,
          sourceId: source.id,
          sourceName: source.name,
          chapters: null,
        };
      }
    }
    return null;
  }

  // MARK: changing matches

  /** A match picked by hand ("Search manually" or "Change match"). */
  async choose(id: number, manga: MangaCard, source: SourceInfo | undefined) {
    q.choose(this.items, id, {
      id: manga.id,
      title: manga.title,
      thumbnailUrl: manga.thumbnailUrl,
      sourceId: manga.sourceId,
      sourceName: source?.name ?? '',
      chapters: null,
    });
    const chapters = await this.#services.chapters(manga.id).catch(() => null);
    q.setChapters(this.items, id, manga.id, chapters);
  }

  setSkipped(id: number, skipped: boolean) {
    q.setSkipped(this.items, id, skipped);
  }

  // MARK: migrating

  /** Migrates every ready series, `concurrency` at a time, then shows the summary. Cancel stops after the running ones. */
  migrateAll(concurrency = MIGRATE_CONCURRENCY): Promise<void> {
    if (this.#migrating) return this.#migrating;
    const ids = this.ready.map((i) => i.series.id);
    if (!ids.length) {
      this.phase = 'finished';
      return Promise.resolve();
    }
    this.phase = 'migrating';
    this.cancelled = false;
    this.migratedInRun = 0;
    this.runTotal = ids.length;
    const queue = [...ids];
    const worker = async () => {
      for (;;) {
        if (this.cancelled) return;
        const id = queue.shift();
        if (id === undefined) return;
        await this.#migrate(id);
      }
    };
    this.#migrating = Promise.all(Array.from({ length: Math.max(1, concurrency) }, worker))
      .then(() => {
        q.resetInterrupted(this.items);
        this.phase = 'finished';
      })
      .finally(() => (this.#migrating = null));
    return this.#migrating;
  }

  async #migrate(id: number) {
    const item = q.find(this.items, id);
    if (!item || !item.candidate || !q.isReady(item)) return;
    q.setOutcome(this.items, id, 'migrating');
    try {
      await this.#services.migrate(item.series, item.candidate);
      q.setOutcome(this.items, id, 'migrated');
    } catch (e) {
      q.setOutcome(this.items, id, 'failed', message(e));
    }
    this.migratedInRun += 1;
  }

  cancelMigration() {
    this.cancelled = true;
  }

  /** Back to the list with the failures pending again, to fix their matches or run "Migrate all" again. */
  retryFailed() {
    q.retryFailed(this.items);
    this.phase = 'matching';
  }

  /** Back to the list after the summary. */
  backToList() {
    this.phase = 'matching';
  }
}
