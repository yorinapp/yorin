/**
 * Search across chapters in the webview: the chapter text comes from the core (`chapterOpen`), is cut into the
 * reader's blocks with the reader's own `sanitize`, and matched with the reader's own `findMatches`, so the offsets
 * are the ones the reader marks and a result can open at its exact place. A book searches every chapter; a web
 * novel the downloaded ones plus the open one.
 */
import { sanitize, type Block } from '../../../../../shared/novel-reader/src/sanitize';
import { findMatches, snippet, MIN_QUERY } from '../../../../../shared/novel-reader/src/search';

export interface SearchChapter {
  id: number;
  name: string;
  downloaded: boolean;
}

export interface Hit {
  block: number;
  start: number;
  end: number;
  before: string;
  hit: string;
  after: string;
}

export interface ChapterHits {
  chapterId: number;
  name: string;
  hits: Hit[];
}

type Text = Pick<Block, 'index' | 'tag' | 'text'>[];

/** Most hits listed per chapter (the page still marks them all). */
export const MAX_HITS_PER_CHAPTER = 60;

export function hitsIn(blocks: Text, query: string): Hit[] {
  return findMatches(blocks, query, MAX_HITS_PER_CHAPTER).map((m) => ({
    block: m.block,
    start: m.start,
    end: m.end,
    ...snippet(blocks.find((b) => b.index === m.block)?.text ?? '', m.start, m.end),
  }));
}

export class BookSearch {
  #cache = new Map<number, Text>();
  #token = 0;

  constructor(
    /** The chapter's HTML (and base url), from `novelsApi.chapterOpen`. */
    private fetchChapter: (id: number) => Promise<{ html: string; baseUrl: string | null }>,
  ) {}

  /** The chapter the reader has open: its text is known without a fetch. */
  seed(id: number, html: string, baseUrl: string | null) {
    this.#cache.set(id, textOf(html, baseUrl));
  }

  clear() {
    this.#cache.clear();
  }

  /** Whether a query is long enough to search. */
  static valid(query: string) {
    return query.trim().length >= MIN_QUERY;
  }

  /** Chapters that can be searched: all of a book, the downloaded ones (and `openId`) of a web novel. */
  static scope(chapters: SearchChapter[], all: boolean, openId: number | null): SearchChapter[] {
    return all ? chapters : chapters.filter((c) => c.downloaded || c.id === openId);
  }

  /**
   * Searches `chapters` in order, three at a time, calling `onChapter` (in chapter order) as each finishes. A new
   * `run` cancels the one before it. Resolves with the number of chapters that could not be read.
   */
  async run(
    chapters: SearchChapter[],
    query: string,
    onChapter: (r: ChapterHits | null, done: number, total: number) => void,
  ): Promise<number> {
    const token = ++this.#token;
    if (!BookSearch.valid(query)) return 0;
    let failed = 0;
    let next = 0;
    let done = 0;
    const ready = new Map<number, ChapterHits | null>();
    let emit = 0;
    const flush = () => {
      while (ready.has(emit)) {
        onChapter(ready.get(emit) ?? null, ++done, chapters.length);
        ready.delete(emit);
        emit++;
      }
    };
    const worker = async () => {
      while (token === this.#token) {
        const i = next++;
        const c = chapters[i];
        if (!c) return;
        let result: ChapterHits | null = null;
        try {
          let text = this.#cache.get(c.id);
          if (!text) {
            const o = await this.fetchChapter(c.id);
            text = textOf(o.html, o.baseUrl);
            this.#cache.set(c.id, text);
          }
          const hits = hitsIn(text, query);
          if (hits.length) result = { chapterId: c.id, name: c.name, hits };
        } catch {
          failed++;
        }
        if (token !== this.#token) return;
        ready.set(i, result);
        flush();
      }
    };
    await Promise.all([worker(), worker(), worker()]);
    return failed;
  }

  cancel() {
    this.#token++;
  }
}

function textOf(html: string, baseUrl: string | null): Text {
  return sanitize(html, { baseUrl: baseUrl ?? undefined }).map((b) => ({
    index: b.index,
    tag: b.tag,
    text: b.text,
  }));
}
