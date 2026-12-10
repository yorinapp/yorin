import { describe, expect, it } from 'vitest';
import type { NovelChapter } from './api';
import { bookProgression, continueBookChapter } from './format';
import { readerSettings } from './frame';
import { mockNovelsApi } from './mock';
import { novelDefaults } from './prefs';

const ch = (order: number, o: Partial<NovelChapter> = {}): NovelChapter => ({
  id: order + 1,
  novelId: 1,
  url: `/c/${order}`,
  name: `Section ${order + 1}`,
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
  downloaded: true,
  ...o,
});

describe('reading a downloaded book (EPUB)', () => {
  it('saves a locator and reopens at the same place, also through the title page entry', async () => {
    const lib = await mockNovelsApi.library(['book']);
    const book = lib.find((b) => b.fileFormat === 'epub' && !b.fileMissing && b.total > 1)!;
    const list = await mockNovelsApi.chapters(book.id);
    const second = list[1]!;
    const locator = JSON.stringify({ chapter: String(second.id), block: 7, offset: 31, progression: 0.42 });
    await mockNovelsApi.savePosition(second.id, locator, 0.42, false, 1000);
    // The reader opens the chapter with the saved locator (it passes it on in `open`).
    const open = await mockNovelsApi.chapterOpen(second.id);
    expect(open.locator).toBe(locator);
    expect(open.chapter.progress).toBeCloseTo(0.42);
    // Continue on the title page, and from the library, lands on that same spine item.
    const after = await mockNovelsApi.chapters(book.id);
    expect(continueBookChapter(after)?.id).toBe(second.id);
  });

  it('continues at the spine item read last, and only moves on once it was read to its end', () => {
    expect(continueBookChapter([])).toBeNull();
    expect(continueBookChapter([ch(0), ch(1), ch(2)])?.id).toBe(1);
    // A cover (one page: read at once, no progress) then a half-read section: stay in the section.
    const mid = [ch(0, { read: true, lastRead: 5 }), ch(1, { progress: 0.4, lastRead: 9 }), ch(2)];
    expect(continueBookChapter(mid)?.id).toBe(2);
    // Section 2 was read before, then the user went back into section 1 and scrolled: Continue follows `lastRead`.
    const back = [
      ch(0, { read: true, progress: 0.3, lastRead: 20 }),
      ch(1, { read: true, progress: 1, lastRead: 10 }),
    ];
    expect(continueBookChapter(back)?.id).toBe(1);
    // Only the cover was opened: go on to the next item. A finished last item stays.
    expect(continueBookChapter([ch(0, { read: true, lastRead: 5 }), ch(1)])?.id).toBe(2);
    expect(continueBookChapter([ch(0, { read: true, progress: 1, lastRead: 5 })])?.id).toBe(1);
  });

  it("shows the whole book's progress, not the spine item's", () => {
    expect(bookProgression(1, 10, 0)).toBe(0);
    expect(bookProgression(3, 10, 0.5)).toBeCloseTo(0.25);
    expect(bookProgression(10, 10, 1)).toBe(1);
    expect(bookProgression(0, 0, 0.4)).toBeCloseTo(0.4);
  });

  it('opens in paged mode by default and for books (the host never forces scroll)', () => {
    expect(novelDefaults.mode).toBe('paged');
    expect(readerSettings(novelDefaults, false, false).mode).toBe('paged');
    expect(readerSettings({ ...novelDefaults, mode: 'scroll' }, false, false).mode).toBe('scroll');
  });
});
