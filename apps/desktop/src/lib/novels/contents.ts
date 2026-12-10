import type { NovelChapter, NovelContentsNode } from './api';
import type { OutlineEntry } from './pdf';
import { groupByVolume, matchesChapter, sortChapters, WORDS_PER_MINUTE } from './format';

/**
 * The rows of a Contents list: a book's table of contents, or a web novel's chapters under their volumes. The title
 * page and the reader's contents panel show the same tree (`ContentsList.svelte`).
 */
export type ReadState = 'read' | 'current' | 'unread';

export interface ContentsNode {
  /** Stable within one tree (collapse state and keyed rendering). */
  key: string;
  title: string;
  /** The chapter it opens; none for a heading without a page. */
  chapterId: number | null;
  href: string;
  level: number;
  /** Estimated reading time; none when unknown (web novels show a date instead). */
  minutes: number | null;
  readState: ReadState;
  progress: number;
  children: ContentsNode[];
  /** A web novel's chapter number, shown in front of the title. */
  number?: number | null;
  /** A web novel's upload date (ms), shown when there are no minutes. */
  date?: number;
  downloaded?: boolean;
  bookmark?: boolean;
  /** A heading's own summary ("12 chapters · read"), shown where the minutes go. */
  summary?: string;
}

export type ChapterFilter = 'all' | 'unread' | 'downloaded';

/** A book's tree from the core, turning words into minutes at `wpm`. */
export function fromCore(
  nodes: NovelContentsNode[],
  wpm: number = WORDS_PER_MINUTE,
  prefix = '',
): ContentsNode[] {
  return nodes.map((n, i) => {
    const key = `${prefix}${i}`;
    return {
      key,
      title: n.title,
      chapterId: n.chapterId,
      href: n.href,
      level: n.level,
      minutes: n.words > 0 ? Math.max(1, Math.round(n.words / Math.max(50, wpm))) : null,
      readState: n.readState as ReadState,
      progress: n.progress,
      children: fromCore(n.children, wpm, `${key}.`),
    };
  });
}

/** A web novel's chapters as a tree: volumes as headings when any chapter has one, else a flat list. */
export function fromChapters(
  chapters: NovelChapter[],
  opts: { query?: string; newestFirst?: boolean; filter?: ChapterFilter } = {},
): ContentsNode[] {
  const filter = opts.filter ?? 'all';
  let list = chapters.filter((c) => matchesChapter(c, opts.query ?? ''));
  if (filter === 'unread') list = list.filter((c) => !c.read);
  if (filter === 'downloaded') list = list.filter((c) => c.downloaded);
  list = sortChapters(list, opts.newestFirst ?? false);
  const leaf = (c: NovelChapter, level: number): ContentsNode => ({
    key: `c${c.id}`,
    title: c.name,
    chapterId: c.id,
    href: c.url,
    level,
    minutes: null,
    readState: c.read ? 'read' : c.progress > 0 ? 'current' : 'unread',
    progress: c.progress,
    children: [],
    number: c.number,
    date: c.dateUpload,
    downloaded: c.downloaded,
    bookmark: c.bookmark,
  });
  if (!chapters.some((c) => c.volume != null)) return list.map((c) => leaf(c, 1));
  return groupByVolume(list).map((g) => ({
    key: g.key,
    title: g.name,
    chapterId: null,
    href: '',
    level: 1,
    minutes: null,
    readState: g.chapters.every((c) => c.read)
      ? 'read'
      : g.chapters.some((c) => c.progress > 0)
        ? 'current'
        : 'unread',
    progress: 0,
    children: g.chapters.map((c) => leaf(c, 2)),
    summary: `${g.chapters.length} ${g.chapters.length === 1 ? 'chapter' : 'chapters'}${g.chapters.every((c) => c.read) ? ' · read' : ''}`,
  }));
}

/** Keeps the entries whose title matches `query`, and the headings above them. */
export function filterTree(nodes: ContentsNode[], query: string): ContentsNode[] {
  const q = query.trim().toLowerCase();
  if (!q) return nodes;
  const walk = (list: ContentsNode[]): ContentsNode[] =>
    list.flatMap((n) => {
      const kids = walk(n.children);
      if (n.title.toLowerCase().includes(q))
        return [{ ...n, children: n.children.length ? n.children : kids }];
      return kids.length ? [{ ...n, children: kids }] : [];
    });
  return walk(nodes);
}

/** Every node that opens a chapter (once per chapter), in reading order. */
export function openable(nodes: ContentsNode[]): ContentsNode[] {
  const seen = new Set<number>();
  const out: ContentsNode[] = [];
  const walk = (list: ContentsNode[]) => {
    for (const n of list) {
      if (n.chapterId != null && !seen.has(n.chapterId)) {
        seen.add(n.chapterId);
        out.push(n);
      }
      walk(n.children);
    }
  };
  walk(nodes);
  return out;
}

/** The estimated minutes of everything in the tree (leaf minutes, headings count what they hold). */
export function totalMinutes(nodes: ContentsNode[]): number {
  let sum = 0;
  const walk = (list: ContentsNode[]) => {
    for (const n of list) {
      if (n.chapterId != null) sum += n.minutes ?? 0;
      else if (!n.children.length) sum += n.minutes ?? 0;
      walk(n.children);
    }
  };
  walk(nodes);
  return sum;
}

/** "5 min", "1 h 5 min": the row's reading time. */
export function minutesLabel(minutes: number): string {
  const m = Math.max(1, Math.round(minutes));
  if (m < 60) return `${m} min`;
  const h = Math.floor(m / 60);
  const r = m % 60;
  return r ? `${h} h ${r} min` : `${h} h`;
}

/** A PDF's outline as a tree (entries come flat with their depth); a row opens the PDF at its page. */
export function fromOutline(entries: OutlineEntry[], chapterId: number): ContentsNode[] {
  const root: ContentsNode[] = [];
  const stack: ContentsNode[][] = [root];
  entries.forEach((e, i) => {
    const depth = Math.min(e.depth, stack.length - 1);
    const node: ContentsNode = {
      key: `o${i}`,
      title: e.title,
      chapterId,
      href: `pdf-page:${e.page}`,
      level: depth,
      minutes: null,
      readState: 'unread',
      progress: 0,
      children: [],
    };
    (stack[depth] as ContentsNode[]).push(node);
    stack.length = depth + 1;
    stack.push(node.children);
  });
  return root;
}

/** The 0-based page an outline row opens, or null for any other row. */
export function outlinePage(n: Pick<ContentsNode, 'href'>): number | null {
  const m = /^pdf-page:(\d+)$/.exec(n.href);
  return m ? Number(m[1]) : null;
}
