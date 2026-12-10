import { api } from '$lib/api';
import type { MangaCard, SourceInfo } from '$lib/api/types';
import { currentSummary, remoteSummary } from './runner';
import type { ChapterSummary } from './logic';

/** One source's answer to the migration search. */
export type ResultRow = {
  source: SourceInfo;
  state: 'loading' | 'done' | 'error';
  items: MangaCard[];
  error: unknown;
};

export type CandidateChapters =
  { state: 'loading' } | { state: 'loaded'; summary: ChapterSummary } | { state: 'failed' };

/** Results per chosen source for one query, kept per source so a failure or a Cloudflare check shows on its own row. */
export class MigrationSearch {
  rows = $state<ResultRow[]>([]);
  query = $state('');
  #gen = 0;

  run(query: string, sources: SourceInfo[]) {
    const gen = ++this.#gen;
    this.query = query.trim();
    this.rows = sources.map((source) => ({ source, state: 'loading', items: [], error: null }));
    sources.forEach((s, i) => void this.#one(s, i, gen));
  }

  retry(i: number) {
    const r = this.rows[i];
    if (!r) return;
    this.rows[i] = { ...r, state: 'loading', error: null };
    void this.#one(r.source, i, this.#gen);
  }

  async #one(source: SourceInfo, i: number, gen: number) {
    try {
      const page = await api.search(source.id, 1, this.query, null);
      if (gen === this.#gen) this.rows[i] = { source, state: 'done', items: page.mangas, error: null };
    } catch (e) {
      if (gen === this.#gen) this.rows[i] = { source, state: 'error', items: [], error: e };
    }
  }

  cancel() {
    this.#gen++;
  }
}

/** Chapter counts of the current entry and of migration candidates, fetched from their sources on demand. */
export class MigrationChapters {
  current = $state<ChapterSummary | null>(null);
  candidates = $state<Record<number, CandidateChapters>>({});

  async loadCurrent(mangaId: number) {
    if (this.current) return;
    this.current = await currentSummary(mangaId);
  }

  async load(mangaId: number) {
    if (this.candidates[mangaId]) return;
    this.candidates[mangaId] = { state: 'loading' };
    const summary = await remoteSummary(mangaId);
    this.candidates[mangaId] = summary ? { state: 'loaded', summary } : { state: 'failed' };
  }
}
