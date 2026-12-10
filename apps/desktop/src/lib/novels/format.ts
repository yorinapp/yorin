import { novelPageState } from './pageState';
import type { Novel, NovelChapter, NovelKind, NovelLibraryEntry } from './api';

/** Reading speed behind every "time left" (`docs/NOVELS_PLAN.md` Behaviour 4). */
export const WORDS_PER_MINUTE = 230;
/**
 * The core stores no word counts, so a chapter is assumed to be about this long (a typical web novel chapter) until
 * the reader has it open and counts the real words.
 */
export const ASSUMED_WORDS_PER_CHAPTER = 2100;

export const kindLabel: Record<NovelKind, string> = { web: 'Web novel', light: 'Light novel', book: 'Book' };

export function statusLabel(status: number): string {
  switch (status) {
    case 1:
      return 'Ongoing';
    case 2:
      return 'Completed';
    case 3:
      return 'Licensed';
    case 4:
      return 'Publishing finished';
    case 5:
      return 'Cancelled';
    case 6:
      return 'On hiatus';
    default:
      return '';
  }
}

/** "6 min" / "about 3 h" / "3 h 20 min" for a number of minutes. */
export function duration(minutes: number): string {
  const m = Math.max(0, Math.round(minutes));
  if (m < 1) return 'under a minute';
  if (m < 60) return `${m} min`;
  const h = Math.floor(m / 60);
  const r = m % 60;
  if (h >= 10 || r === 0) return `${h} h`;
  return `${h} h ${r} min`;
}

export function wordsToMinutes(words: number, wpm = WORDS_PER_MINUTE): number {
  return words / wpm;
}

/** Words in chapter HTML, roughly: tags dropped, runs of letters and digits counted. */
export function countWords(html: string): number {
  const text = html
    .replace(/<(script|style)[\s\S]*?<\/\1>/gi, ' ')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&[a-z#0-9]+;/gi, ' ');
  return text.match(/[\p{L}\p{N}][\p{L}\p{N}'’-]*/gu)?.length ?? 0;
}

/** "40% · 6 min left in chapter" under the reader's slider. */
export function chapterLeftLabel(progression: number, words: number, wpm = WORDS_PER_MINUTE): string {
  const p = Math.max(0, Math.min(1, progression));
  const left = wordsToMinutes(words * (1 - p), wpm);
  return `${Math.round(p * 100)}% · ${left < 1 ? 'under a minute' : duration(left)} left in chapter`;
}

/**
 * "15% · about 3 h left" on the title page, from the chapters still to read (the current one by its progress).
 * `words` holds the reader's measured word counts by chapter id; other chapters count as the assumed length.
 */
export function bookLeftLabel(
  chapters: NovelChapter[],
  words: Record<number, number> = {},
): { percent: number; label: string } | null {
  if (!chapters.length) return null;
  const done = chapters.reduce((n, c) => n + (c.read ? 1 : c.progress), 0);
  const percent = Math.round((done / chapters.length) * 100);
  const left = chapters.length - done;
  if (left <= 0.01) return { percent: 100, label: 'Finished' };
  const wordsLeft = chapters.reduce(
    (n, c) => n + (words[c.id] ?? ASSUMED_WORDS_PER_CHAPTER) * (c.read ? 0 : 1 - c.progress),
    0,
  );
  const minutes = wordsToMinutes(wordsLeft);
  return { percent, label: `${percent}% · about ${duration(minutes)} left` };
}

/**
 * The badge on a library cover: `Ch. 48/312` for web novels; `EPUB · 62%` / `PDF` for books we read, `MOBI` for
 * books that open in another app. Decided by the entry's url and format (`pageState.ts`), not its kind tag.
 */
export function libraryBadge(
  e: Pick<NovelLibraryEntry, 'url' | 'fileFormat' | 'total' | 'readCount' | 'progress'>,
): string {
  const state = novelPageState({
    url: e.url,
    fileFormat: e.fileFormat,
    hasBookFiles: false,
    chapterCount: e.total,
    fileMissing: false,
  });
  if (state.entry === 'book') {
    const pct = Math.round(e.progress * 100);
    return state.reader === 'external' || pct <= 0 ? state.badge! : `${state.badge} · ${pct}%`;
  }
  return e.total ? `Ch. ${e.readCount}/${e.total}` : '';
}

/** The chapter to open for Continue: the chapter in progress, else the first unread one after the last read. */
export function continueChapter(chapters: NovelChapter[]): NovelChapter | null {
  if (!chapters.length) return null;
  const started = chapters.filter((c) => !c.read && (c.progress > 0 || c.lastRead > 0));
  if (started.length) return started.reduce((a, b) => (b.lastRead > a.lastRead ? b : a));
  const lastRead = chapters.reduce((idx, c, i) => (c.read ? i : idx), -1);
  return chapters.slice(lastRead + 1).find((c) => !c.read) ?? chapters[chapters.length - 1]!;
}

/**
 * Where a book's Continue goes: the spine item read last (by `lastRead`), at its saved locator. Only when that item
 * was read to its end (or was a one-page item such as a cover) does it go on to the next one. A book with no
 * reading yet starts at its first item. Plugin novels keep `continueChapter` (the first unread chapter).
 */
export function continueBookChapter(chapters: NovelChapter[]): NovelChapter | null {
  if (!chapters.length) return null;
  const seen = chapters.filter((c) => c.lastRead > 0);
  if (!seen.length) return chapters[0]!;
  const last = seen.reduce((a, b) => (b.lastRead > a.lastRead ? b : a));
  const finished = last.read && (last.progress >= 0.95 || last.progress <= 0.001);
  if (!finished) return last;
  const at = chapters.findIndex((c) => c.id === last.id);
  return chapters[at + 1] ?? last;
}

/** The whole book's progress (0..1) from the spine position (`index` is 1-based) and the progress inside the item. */
export function bookProgression(index: number, total: number, inChapter: number): number {
  if (total <= 0 || index <= 0) return Math.min(1, Math.max(0, inChapter));
  return Math.min(1, Math.max(0, (index - 1 + Math.min(1, Math.max(0, inChapter))) / total));
}

/**
 * A chapter's label. Plugin novels number their chapters (`Ch. 48`); a book's spine position is no chapter number,
 * so books (EPUB, PDF, OPDS, Gutenberg: kind `book`) always show the chapter's name.
 */
export function chapterLabel(c: Pick<NovelChapter, 'number' | 'name'>, kind?: NovelKind): string {
  if (kind === 'book') return c.name;
  return c.number != null ? `Ch. ${trimNumber(c.number)}` : c.name;
}

/** `text` cut to `max` characters with an ellipsis. */
export function truncate(text: string, max: number): string {
  const t = text.trim();
  return t.length <= max ? t : `${t.slice(0, Math.max(1, max - 1)).trimEnd()}…`;
}

const trimNumber = (n: number) => (Number.isInteger(n) ? String(n) : String(n));

export interface VolumeGroup {
  key: string;
  name: string;
  chapters: NovelChapter[];
}

/** Chapters by volume in the source's order; chapters without a volume sit in one group (named "Chapters" when alone). */
export function groupByVolume(chapters: NovelChapter[]): VolumeGroup[] {
  const groups = new Map<string, VolumeGroup>();
  const named = chapters.some((c) => c.volume != null);
  for (const c of chapters) {
    const key = c.volume != null ? `v${c.volume}` : 'none';
    let g = groups.get(key);
    if (!g) {
      g = {
        key,
        name: c.volume != null ? `Volume ${trimNumber(c.volume)}` : named ? 'Other chapters' : 'Chapters',
        chapters: [],
      };
      groups.set(key, g);
    }
    g.chapters.push(c);
  }
  return [...groups.values()];
}

export function sortChapters(chapters: NovelChapter[], newestFirst: boolean): NovelChapter[] {
  const list = [...chapters].sort((a, b) => a.order - b.order);
  return newestFirst ? list.reverse() : list;
}

export function matchesChapter(c: NovelChapter, query: string): boolean {
  const q = query.trim().toLowerCase();
  if (!q) return true;
  return (
    c.name.toLowerCase().includes(q) || (c.number != null && String(c.number) === q.replace(/^ch\.?\s*/, ''))
  );
}

export function authorLine(n: Pick<Novel, 'author' | 'artist'>): string {
  if (n.author && n.artist && n.artist !== n.author) return `by ${n.author} · illustrated by ${n.artist}`;
  return n.author ? `by ${n.author}` : '';
}

/** "Mon 2 Nov" style, short; empty for 0. */
export function shortDate(ms: number): string {
  if (!ms) return '';
  return new Date(ms).toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
}

/**
 * The reader's own speed: words that went by while the reader was active. It counts only after 10 minutes of
 * reading (and a few hundred words), and then stays inside a believable range.
 */
export class SpeedMeter {
  #words = 0;
  #ms = 0;

  /** One stretch of reading: `words` crossed in `ms` of active time. Pauses (long gaps) are the caller's to drop. */
  add(words: number, ms: number) {
    if (words <= 0 || ms <= 0) return;
    this.#words += words;
    this.#ms += ms;
  }

  get wpm(): number {
    if (this.#ms < 10 * 60_000 || this.#words < 400) return WORDS_PER_MINUTE;
    return Math.min(600, Math.max(100, this.#words / (this.#ms / 60_000)));
  }
}

/** A file size for a list ("48 KB", "3.2 MB"). */
export function fileSize(bytes: number): string {
  if (bytes < 1000) return `${bytes} B`;
  const units = ['KB', 'MB', 'GB'];
  let v = bytes / 1000;
  let i = 0;
  while (v >= 1000 && i < units.length - 1) {
    v /= 1000;
    i++;
  }
  return `${v >= 100 || Number.isInteger(v) ? Math.round(v) : v.toFixed(1)} ${units[i]}`;
}
