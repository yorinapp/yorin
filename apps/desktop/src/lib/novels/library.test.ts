import { describe, expect, it } from 'vitest';
import type { NovelLibraryEntry } from './api';
import { filterNovels, sortNovels } from './library';

const e = (id: number, o: Partial<NovelLibraryEntry> = {}): NovelLibraryEntry => ({
  id,
  sourceId: '1',
  sourceName: null,
  kind: 'web',
  title: `Novel ${id}`,
  author: null,
  coverUrl: null,
  status: 1,
  categoryIds: [],
  total: 10,
  unread: 0,
  readCount: 0,
  newChapters: 0,
  progress: 0,
  dateAdded: id,
  lastRead: 0,
  latestFetch: 0,
  fileMissing: false,
  url: `novel/${id}`,
  fileFormat: null,
  ...o,
});

describe('novel library view', () => {
  const list = [
    e(1, { kind: 'web', unread: 3, categoryIds: [7] }),
    e(2, { kind: 'light', title: 'Moon Atlas', author: 'A. Writer' }),
    e(3, { kind: 'book', unread: 1 }),
  ];
  it('filters by kind chips, unread, downloaded, category and text', () => {
    const none = new Set<number>();
    expect(filterNovels(list, { chips: [], category: 'all' }, none).length).toBe(3);
    expect(filterNovels(list, { chips: ['web', 'book'], category: 'all' }, none).map((x) => x.id)).toEqual([
      1, 3,
    ]);
    expect(filterNovels(list, { chips: ['unread'], category: 'all' }, none).map((x) => x.id)).toEqual([1, 3]);
    expect(
      filterNovels(list, { chips: ['downloaded'], category: 'all' }, new Set([2])).map((x) => x.id),
    ).toEqual([2]);
    expect(filterNovels(list, { chips: [], category: '7' }, none).map((x) => x.id)).toEqual([1]);
    expect(filterNovels(list, { chips: [], category: '0' }, none).map((x) => x.id)).toEqual([2, 3]);
    expect(filterNovels(list, { chips: [], category: 'all' }, none, 'writer').map((x) => x.id)).toEqual([2]);
  });
  it('sorts', () => {
    expect(sortNovels(list, 'title', true).map((x) => x.id)).toEqual([2, 1, 3]);
    expect(sortNovels(list, 'unread', false).map((x) => x.id)).toEqual([1, 3, 2]);
    expect(sortNovels(list, 'dateAdded', false).map((x) => x.id)).toEqual([3, 2, 1]);
  });
});
