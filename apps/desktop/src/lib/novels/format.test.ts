import { describe, expect, it } from 'vitest';
import type { NovelChapter } from './api';
import {
  bookLeftLabel,
  chapterLabel,
  chapterLeftLabel,
  continueChapter,
  countWords,
  duration,
  fileSize,
  groupByVolume,
  libraryBadge,
  matchesChapter,
  SpeedMeter,
  truncate,
} from './format';

const ch = (order: number, o: Partial<NovelChapter> = {}): NovelChapter => ({
  id: order + 1,
  novelId: 1,
  url: `/c/${order}`,
  name: `Chapter ${order + 1}`,
  number: order + 1,
  volume: null,
  order,
  dateUpload: 0,
  dateFetch: 0,
  read: false,
  bookmark: false,
  locator: null,
  progress: 0,
  lastRead: 0,
  downloaded: false,
  ...o,
});

describe('novel formatting', () => {
  it('formats durations', () => {
    expect(duration(0.2)).toBe('under a minute');
    expect(duration(6)).toBe('6 min');
    expect(duration(200)).toBe('3 h 20 min');
    expect(duration(600)).toBe('10 h');
  });

  it('counts words in HTML', () => {
    expect(countWords('<p>One two <b>three</b></p><script>var a = 1;</script>&nbsp;four')).toBe(4);
  });

  it('labels the chapter and the book', () => {
    expect(chapterLeftLabel(0.4, 2300)).toBe('40% · 6 min left in chapter');
    expect(bookLeftLabel([])).toBeNull();
    expect(bookLeftLabel([ch(0, { read: true }), ch(1)])?.percent).toBe(50);
    expect(bookLeftLabel([ch(0, { read: true })])?.label).toBe('Finished');
    // Measured chapters use their words, the rest the 2100-word estimate (230 wpm: 4600 words = 20 min).
    expect(bookLeftLabel([ch(0), ch(1)], { 1: 2300 })?.label).toBe('0% · about 19 min left');
    expect(bookLeftLabel([ch(0), ch(1)])?.label).toBe('0% · about 18 min left');
  });

  it('badges library covers', () => {
    expect(
      libraryBadge({ url: 'novel/x', fileFormat: null, total: 312, readCount: 48, progress: 0.15 }),
    ).toBe('Ch. 48/312');
    const book = { url: 'sha256:ab', total: 12, readCount: 2, progress: 0.62 };
    expect(libraryBadge({ ...book, fileFormat: 'epub' })).toBe('EPUB · 62%');
    expect(libraryBadge({ ...book, fileFormat: 'pdf', progress: 0 })).toBe('PDF');
    expect(libraryBadge({ ...book, fileFormat: 'fb2.zip' })).toBe('FB2.ZIP');
    // A user's "book" tag on a web novel changes nothing.
    expect(libraryBadge({ url: 'novel/x', fileFormat: null, total: 12, readCount: 2, progress: 0.62 })).toBe(
      'Ch. 2/12',
    );
  });

  it('picks the chapter to continue', () => {
    expect(continueChapter([])).toBeNull();
    expect(continueChapter([ch(0), ch(1)])?.id).toBe(1);
    expect(continueChapter([ch(0, { read: true }), ch(1), ch(2)])?.id).toBe(2);
    expect(continueChapter([ch(0, { read: true }), ch(1, { progress: 0.4, lastRead: 5 }), ch(2)])?.id).toBe(
      2,
    );
    expect(continueChapter([ch(0, { read: true })])?.id).toBe(1);
  });

  it('groups by volume and searches chapters', () => {
    const g = groupByVolume([ch(0, { volume: 1 }), ch(1, { volume: 1 }), ch(2, { volume: 2 }), ch(3)]);
    expect(g.map((x) => [x.name, x.chapters.length])).toEqual([
      ['Volume 1', 2],
      ['Volume 2', 1],
      ['Other chapters', 1],
    ]);
    expect(groupByVolume([ch(0)])[0]!.name).toBe('Chapters');
    expect(matchesChapter(ch(2), 'chapter 3')).toBe(true);
    expect(matchesChapter(ch(2), '3')).toBe(true);
    expect(matchesChapter(ch(2), 'nope')).toBe(false);
  });

  it("measures the reader's speed only after ten minutes", () => {
    const m = new SpeedMeter();
    m.add(1000, 4 * 60_000);
    expect(m.wpm).toBe(230);
    m.add(2000, 7 * 60_000);
    expect(Math.round(m.wpm)).toBe(273);
    m.add(100000, 60_000);
    expect(m.wpm).toBe(600);
  });
});

describe('chapter labels', () => {
  it('names book chapters and numbers plugin chapters', () => {
    expect(chapterLabel({ number: 3, name: 'The River' }, 'book')).toBe('The River');
    expect(chapterLabel({ number: 3, name: 'The River' }, 'web')).toBe('Ch. 3');
    expect(chapterLabel({ number: null, name: 'Prologue' })).toBe('Prologue');
    expect(truncate('A very long chapter name that goes on', 12)).toBe('A very long…');
  });
});

describe('fileSize', () => {
  it('scales and rounds', () => {
    expect(fileSize(512)).toBe('512 B');
    expect(fileSize(48213)).toBe('48.2 KB');
    expect(fileSize(3_200_000)).toBe('3.2 MB');
    expect(fileSize(524_288_000)).toBe('524 MB');
  });
});
