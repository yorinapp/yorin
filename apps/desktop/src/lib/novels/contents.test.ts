import { describe, expect, it } from 'vitest';
import type { NovelChapter, NovelContentsNode } from './api';
import {
  filterTree,
  fromChapters,
  fromCore,
  fromOutline,
  outlinePage,
  minutesLabel,
  openable,
  totalMinutes,
} from './contents';

const core = (
  title: string,
  id: number | null,
  words: number,
  children: NovelContentsNode[] = [],
): NovelContentsNode => ({
  title,
  chapterId: id,
  href: `${title}.xhtml`,
  level: 1,
  words,
  readState: 'unread',
  progress: 0,
  children,
});

const chapter = (id: number, volume: number | null, over: Partial<NovelChapter> = {}): NovelChapter => ({
  id,
  novelId: 1,
  url: `c/${id}`,
  name: `Chapter ${id}`,
  number: id,
  volume,
  order: id,
  dateUpload: 0,
  dateFetch: 0,
  read: false,
  bookmark: false,
  locator: null,
  progress: 0,
  lastRead: 0,
  downloaded: false,
  ...over,
});

describe('contents', () => {
  it('turns words into minutes at the pace', () => {
    const tree = fromCore([core('Part', null, 460, [core('Dusk', 1, 230), core('Empty', 2, 0)])], 230);
    expect(tree[0]!.minutes).toBe(2);
    expect(tree[0]!.children[0]!.minutes).toBe(1);
    expect(tree[0]!.children[1]!.minutes).toBeNull();
    expect(tree[0]!.children[1]!.key).toBe('0.1');
  });

  it('lists openable entries once and totals their time', () => {
    const tree = fromCore(
      [core('Part', null, 400, [core('A', 1, 230), core('A again', 1, 0), core('B', 2, 460)])],
      230,
    );
    expect(openable(tree).map((n) => n.chapterId)).toEqual([1, 2]);
    expect(totalMinutes(tree)).toBe(3);
  });

  it('keeps a match and the headings above it', () => {
    const tree = fromCore(
      [core('Part one', null, 0, [core('Dusk', 1, 1), core('Salt', 2, 1)]), core('Epilogue', 3, 1)],
      230,
    );
    const hit = filterTree(tree, 'salt');
    expect(hit).toHaveLength(1);
    expect(hit[0]!.children.map((n) => n.title)).toEqual(['Salt']);
    expect(filterTree(tree, 'part one')[0]!.children).toHaveLength(2);
    expect(filterTree(tree, '')).toBe(tree);
  });

  it('groups a web novel by volume, sorts, filters and labels states', () => {
    const list = [
      chapter(1, 1, { read: true }),
      chapter(2, 1, { progress: 0.4 }),
      chapter(3, 2, { downloaded: true }),
    ];
    const tree = fromChapters(list);
    expect(tree.map((n) => n.title)).toEqual(['Volume 1', 'Volume 2']);
    expect(tree[0]!.children.map((n) => n.readState)).toEqual(['read', 'current']);
    expect(tree[1]!.summary).toBe('1 chapter');
    expect(fromChapters(list, { filter: 'downloaded' }).map((n) => n.title)).toEqual(['Volume 2']);
    expect(fromChapters(list, { filter: 'unread' })[0]!.children).toHaveLength(1);
    expect(fromChapters(list, { newestFirst: true })[0]!.title).toBe('Volume 2');
    expect(fromChapters([chapter(1, null), chapter(2, null)]).map((n) => n.level)).toEqual([1, 1]);
  });

  it('formats minutes', () => {
    expect(minutesLabel(0.2)).toBe('1 min');
    expect(minutesLabel(65)).toBe('1 h 5 min');
    expect(minutesLabel(120)).toBe('2 h');
  });
});

describe('PDF outline rows', () => {
  it('nests rows by depth and keeps the page in the href', () => {
    const tree = fromOutline(
      [
        { title: 'One', page: 0, depth: 0 },
        { title: 'One A', page: 2, depth: 1 },
        { title: 'One A i', page: 3, depth: 2 },
        { title: 'Two', page: 8, depth: 0 },
        { title: 'Odd jump', page: 9, depth: 3 },
      ],
      42,
    );
    expect(tree.map((n) => n.title)).toEqual(['One', 'Two']);
    expect(tree[0]!.children[0]!.children[0]!.title).toBe('One A i');
    expect(tree[1]!.children.map((n) => n.title)).toEqual(['Odd jump']);
    expect(tree[0]!.chapterId).toBe(42);
    expect(outlinePage(tree[0]!.children[0]!)).toBe(2);
    expect(outlinePage({ href: 'OEBPS/ch1.xhtml' })).toBeNull();
  });
});
