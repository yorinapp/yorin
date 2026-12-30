import { searchableSources, sourcePrefs } from '$lib/sources/prefs.svelte';
import { sourceLanguages } from '$lib/sources/languages.svelte';
import { api, challengeOf, errorText } from '$lib/api';
import type { MangaCard as SourceManga, SourceInfo } from '$lib/api/types';
import { inSearchOrder } from '$lib/manga/library';
import { library, mangaHref, sources } from '$lib/manga/stores.svelte';
import { mediaHref } from '$lib/media/format';
import { mediaApi } from '$lib/media';
import { mediaLibrary } from '$lib/media/library.svelte';
import type { MediaHomeRow } from '$lib/media/types';
import { novelsApi } from '$lib/novels';
import { silentCheck } from '$lib/novels/challenge';
import { novelStore } from '$lib/novels/store.svelte';
import { fuzzyScore } from '$lib/palette/fuzzy';
import { settings } from '$lib/settings/settings.svelte';
import { libraryTitle } from '$lib/tracking/titles';
import {
  groupResults,
  scopedTypes,
  type SearchHit,
  type SearchScope,
  type SearchSection,
  type SearchType,
} from './grouping';
import type { NovelSourceRow } from './novelRows';
import { withTimeout } from './timeout';
import { addQuery, parseHistory, removeQuery } from './history';

/** A manga source's answer, kept per source so the Manga "See all" view can show checks and failures. */
export type SourceRow = {
  source: SourceInfo;
  state: 'loading' | 'done' | 'error';
  items: SourceManga[];
  error: unknown;
};

const HISTORY_KEY = 'yorin.searchHistory';
const SHOW_LIBRARY_KEY = 'yorin.searchShowLibrary';
const FRESH_MS = 5 * 60_000;

/**
 * One global search shared by the ⌘K palette and the Search page: your library (manga and media) at once,
 * then every enabled anime / Movies & TV provider and every installed manga source as they answer. The last
 * query's results are kept for a few minutes so "See all" and the Search page reuse them.
 */
class GlobalSearch {
  query = $state('');
  libraryHits = $state<Extract<SearchHit, { type: 'library' }>[]>([]);
  mediaRows = $state<MediaHomeRow[]>([]);
  /** Novels: one list per installed plugin (first page of its search). */
  novelRows = $state<Extract<SearchHit, { type: 'novel' }>[][]>([]);
  /** Every installed plugin's search, for the rows under "Books" (see `orderNovelRows`). */
  novelSources = $state<NovelSourceRow[]>([]);
  #arrived = 0;
  /** Books from Open Library, Google Books and AniList (the Novels section's "Books" group). */
  bookHits = $state<Extract<SearchHit, { type: 'book' }>[]>([]);
  sourceRows = $state<SourceRow[]>([]);
  /** Providers still answering (media modes + manga sources). */
  pending = $state(0);
  mediaError = $state<string | null>(null);
  /** Anime / Movies & TV providers that failed or timed out (named, not blocking the others). */
  mediaFailed = $state<{ name: string; error: string }[]>([]);
  history = $state<string[]>(load());
  /** "In your library" results shown (Search page and ⌘K); remembered. */
  showLibrary = $state(loadShowLibrary());
  /** The scope of the results held now (a section's search, or `all`). */
  scope = $state<SearchScope>('all');
  #gen = 0;
  #libGen = 0;
  #at = 0;
  #ranFor = '';

  /** Enabled modes, narrowed to `scope` (the held results' scope by default). */
  enabled(scope: SearchScope = this.scope): Record<SearchType, boolean> {
    const m = settings.value.enabledModes;
    return scopedTypes(scope, {
      movie: m.movies,
      tv: m.movies,
      anime: m.anime,
      manga: m.manga,
      novel: m.novels,
    });
  }

  sections(limit?: number): SearchSection[] {
    return groupResults({
      library: this.libraryHits,
      media: this.mediaRows,
      manga: this.sourceRows.map((r) => r.items),
      novels: this.novelRows,
      books: this.bookHits,
      enabled: this.enabled(),
      limit,
      showLibrary: this.showLibrary,
    });
  }

  setShowLibrary(on: boolean) {
    this.showLibrary = on;
    try {
      localStorage.setItem(SHOW_LIBRARY_KEY, on ? '1' : '0');
    } catch {
      // Storage off: the choice lasts until restart.
    }
  }

  get searching() {
    return this.pending > 0;
  }

  /** Library matches only (instant; the palette shows them while it waits to search online). */
  async searchLibrary(q: string, scope: SearchScope = 'all') {
    const term = q.trim();
    const gen = ++this.#libGen;
    this.scope = scope;
    if (!term) {
      this.libraryHits = [];
      return;
    }
    const en = this.enabled(scope);
    const hits: Extract<SearchHit, { type: 'library' }>[] = [];
    if (en.manga) {
      const ids = await api.searchLibrary(term).catch(() => [] as number[]);
      const lower = term.toLowerCase();
      for (const e of inSearchOrder(library.entries, ids, (e) => e.title.toLowerCase().includes(lower)).slice(
        0,
        20,
      ))
        hits.push({
          type: 'library',
          key: `lib:manga:${e.id}`,
          kind: 'manga',
          title: libraryTitle(e.title, 'manga'),
          thumb: e.thumbnailUrl,
          caption: e.author ?? e.sourceName,
          href: mangaHref(e.id),
        });
    }
    if (en.novel) {
      for (const e of novelStore.entries
        .map((e) => ({ e, s: fuzzyScore(term, `${e.title} ${e.author ?? ''}`) }))
        .filter((x): x is { e: (typeof x)['e']; s: number } => x.s !== null && x.s >= 300)
        .sort((a, b) => b.s - a.s)
        .slice(0, 20)
        .map((x) => x.e))
        hits.push({
          type: 'library',
          key: `lib:novel:${e.id}`,
          kind: 'novel',
          title: e.title,
          thumb: e.coverUrl,
          caption: e.author ?? e.sourceName,
          href: `/novel/${e.id}`,
        });
    }
    const media = [...(en.anime ? mediaLibrary.anime : []), ...(en.movie ? mediaLibrary.movies : [])]
      .map((e) => ({ e, s: fuzzyScore(term, e.title) }))
      .filter((x): x is { e: (typeof x)['e']; s: number } => x.s !== null && x.s >= 300)
      .sort((a, b) => b.s - a.s)
      .slice(0, 20);
    for (const { e } of media)
      hits.push({
        type: 'library',
        key: `lib:${e.kind}:${e.id}`,
        kind: e.kind,
        title: e.title,
        thumb: e.thumbnailUrl,
        caption: [e.kind === 'anime' ? 'Anime' : e.kind === 'tv' ? 'TV' : 'Movie', e.year]
          .filter(Boolean)
          .join(' · '),
        href: mediaHref(e.kind, e.id),
      });
    if (gen === this.#libGen) this.libraryHits = hits;
  }

  /** Library and every online provider. Re-running the same query within a few minutes reuses the answer. */
  async run(q: string, opts: { force?: boolean; scope?: SearchScope } = {}) {
    const term = q.trim();
    const scope = opts.scope ?? 'all';
    const key = `${scope}:${term}`;
    if (!opts.force && key === this.#ranFor && Date.now() - this.#at < FRESH_MS) return;
    const gen = ++this.#gen;
    this.query = term;
    this.scope = scope;
    this.#ranFor = key;
    this.#at = Date.now();
    this.mediaRows = [];
    this.novelRows = [];
    this.novelSources = [];
    this.#arrived = 0;
    this.bookHits = [];
    this.sourceRows = [];
    this.mediaError = null;
    this.mediaFailed = [];
    this.pending = 0;
    void this.searchLibrary(term, scope);
    if (!term) return;
    const en = this.enabled(scope);
    const modes = [...(en.anime ? (['anime'] as const) : []), ...(en.movie ? (['movies'] as const) : [])];
    this.pending += modes.length;
    // Per provider: the list first, then each provider's row appears as it answers (25 s cap each).
    const media = modes.map(async (mode) => {
      let providers: { id: string; name: string }[] = [];
      try {
        providers = await withTimeout(mediaApi.searchProviders(mode));
      } catch (e) {
        if (gen === this.#gen) this.mediaError = String((e as { message?: string })?.message ?? e);
      }
      if (gen !== this.#gen) return;
      this.pending += providers.length - 1;
      await Promise.all(
        providers.map((p) =>
          withTimeout(mediaApi.searchOne(p.id, p.name, term))
            .then((row) => {
              if (gen === this.#gen && row) this.mediaRows = [...this.mediaRows, row];
            })
            .catch((e) => {
              if (gen !== this.#gen) return;
              const msg = String((e as { message?: string })?.message ?? e);
              this.mediaFailed = [...this.mediaFailed, { name: p.name, error: msg }];
              this.mediaError = msg;
            })
            .finally(() => gen === this.#gen && this.pending--),
        ),
      );
    });
    const novels: Promise<unknown>[] = [];
    if (en.novel) {
      this.pending++;
      novels.push(
        withTimeout(novelsApi.bookSearch(term))
          .then((r) => {
            if (gen !== this.#gen) return;
            this.bookHits = r.books.map((b) => ({
              type: 'book' as const,
              key: `book:${b.openlibrary ?? b.anilist ?? b.isbn ?? b.google ?? b.title}`,
              title: b.title,
              thumb: b.coverUrl,
              caption: ['Book', b.authors[0]].filter(Boolean).join(' · '),
              book: b,
            }));
          })
          // The catalogues are a nicety: a failure leaves the sources' results alone.
          .catch(() => {})
          .finally(() => gen === this.#gen && this.pending--),
      );
      // Not awaited here: a hung plugin list must not delay the manga sources.
      novels.push(
        withTimeout(novelsApi.sources())
          .then((s) => s.installed.filter((x) => sourceLanguages.shows(x.lang)))
          .catch(() => [])
          .then((installed) => {
            if (gen !== this.#gen) return;
            this.pending += installed.length;
            this.novelSources = installed.map((x) => ({
              sourceId: x.sourceId,
              name: x.name,
              state: 'loading' as const,
              hits: [],
              check: null,
              error: null,
              at: 0,
            }));
            return Promise.all(installed.map((s) => this.#novelSearch(s.sourceId, s.name, term, gen, true)));
          }),
      );
    }
    let manga: Promise<unknown>[] = [];
    if (en.manga) {
      sourcePrefs.load();
      const all = sources.loaded ? sources.list : await withTimeout(sources.load()).catch(() => []);
      const list = searchableSources(
        all.filter((s) => !s.isLocal && sourceLanguages.shows(s.lang)),
        sourcePrefs.pinned,
        sourcePrefs.onlySearchPinned,
      );
      if (gen !== this.#gen) return;
      this.sourceRows = list.map((source) => ({ source, state: 'loading', items: [], error: null }));
      this.pending += list.length;
      manga = list.map((s, i) => this.runSource(s, i, term, gen));
    }
    await Promise.all([...media, ...novels, ...manga]);
  }

  #setNovelRow(sourceId: string, patch: Partial<NovelSourceRow>) {
    this.novelSources = this.novelSources.map((r) => (r.sourceId === sourceId ? { ...r, ...patch } : r));
  }

  /**
   * One plugin's search (first page). A check first tries to pass by itself in the hidden web view (never a
   * window); otherwise the row says "Needs a quick check" with "Confirm in browser" (`confirmNovelCheck`). Any
   * other failure is a compact row with Retry (`retryNovelSource`).
   */
  async #novelSearch(sourceId: string, name: string, term: string, gen: number, first: boolean) {
    try {
      const cards = await withTimeout(novelsApi.search(sourceId, term, 1));
      if (gen !== this.#gen) return;
      const hits = cards.slice(0, 20).map((c) => ({
        type: 'novel' as const,
        key: `novel:${c.novelId}`,
        title: c.title,
        thumb: c.coverUrl,
        caption: name,
        href: `/novel/${c.novelId}`,
        inLibrary: c.inLibrary,
      }));
      this.#setNovelRow(sourceId, { state: 'done', hits, check: null, error: null, at: ++this.#arrived });
      this.novelRows = [...this.novelRows, hits];
    } catch (e) {
      if (gen !== this.#gen) return;
      const ch = challengeOf(e);
      if (ch && first && (await silentCheck(ch.url)) && gen === this.#gen) {
        await this.#novelSearch(sourceId, name, term, gen, false);
        return;
      }
      if (gen !== this.#gen) return;
      this.#setNovelRow(
        sourceId,
        ch
          ? { state: 'check', check: ch, error: null, at: ++this.#arrived }
          : { state: 'error', check: null, error: errorText(e), at: ++this.#arrived },
      );
    } finally {
      if (first && gen === this.#gen) this.pending--;
    }
  }

  /** "Confirm in browser" on a plugin's row: the visible check window, then that plugin's search again in place. */
  async confirmNovelCheck(sourceId: string): Promise<void> {
    const row = this.novelSources.find((x) => x.sourceId === sourceId);
    if (!row?.check) return;
    const solved = await api.openChallenge(row.check.url).catch(() => false);
    if (solved) await this.retryNovelSource(sourceId);
  }

  async retryNovelSource(sourceId: string): Promise<void> {
    const row = this.novelSources.find((x) => x.sourceId === sourceId);
    if (!row) return;
    this.#setNovelRow(sourceId, { state: 'loading', check: null, error: null });
    this.pending++;
    await this.#novelSearch(sourceId, row.name, this.query, this.#gen, true);
  }

  /** One manga source again (after a Cloudflare check). */
  retrySource(i: number) {
    const r = this.sourceRows[i];
    if (!r) return;
    this.sourceRows[i] = { ...r, state: 'loading', error: null };
    this.pending++;
    void this.runSource(r.source, i, this.query, this.#gen);
  }

  private async runSource(s: SourceInfo, i: number, term: string, gen: number) {
    try {
      const res = await withTimeout(api.search(s.id, 1, term, null));
      if (gen !== this.#gen) return;
      this.sourceRows[i] = { source: s, state: 'done', items: res.mangas.slice(0, 24), error: null };
    } catch (e) {
      if (gen !== this.#gen) return;
      this.sourceRows[i] = { source: s, state: 'error', items: [], error: e };
    } finally {
      if (gen === this.#gen) this.pending--;
    }
  }

  remember(q: string) {
    this.history = addQuery(this.history, q);
    save(this.history);
  }

  forget(q: string) {
    this.history = removeQuery(this.history, q);
    save(this.history);
  }

  clearHistory() {
    this.history = [];
    save([]);
  }
}

function load(): string[] {
  try {
    return parseHistory(localStorage.getItem(HISTORY_KEY));
  } catch {
    return [];
  }
}

function loadShowLibrary(): boolean {
  try {
    return localStorage.getItem(SHOW_LIBRARY_KEY) !== '0';
  } catch {
    return true;
  }
}

function save(list: string[]) {
  try {
    localStorage.setItem(HISTORY_KEY, JSON.stringify(list));
  } catch {
    // Private mode or storage off: history just doesn't persist.
  }
}

export const globalSearch = new GlobalSearch();
