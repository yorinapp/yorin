import { afterEach, describe, expect, it, vi } from 'vitest';
import { BookTranslation } from './books.svelte';
import { translationApi } from './index';
import type { BookEvent } from './types';

function setup() {
  const shown: (string | null)[] = [];
  let emit: (e: BookEvent) => void = () => {};
  vi.spyOn(translationApi, 'onBook').mockImplementation(async (fn) => {
    emit = fn;
    return () => {};
  });
  const start = vi.spyOn(translationApi, 'bookStart').mockResolvedValue('job-1');
  const cancel = vi.spyOn(translationApi, 'bookCancel').mockResolvedValue();
  const bt = new BookTranslation({ show: (h) => shown.push(h), toast: () => {} });
  const ev = (e: Partial<BookEvent>): BookEvent => ({
    jobId: 'job-1',
    chapterKey: 'c1',
    state: 'progress',
    done: 0,
    total: 10,
    nextParagraph: 1,
    html: null,
    error: null,
    ...e,
  });
  const chapter = { chapterKey: 'c1', html: '<p>Hola</p>', progression: () => 0.3 };
  return { bt, shown, start, cancel, emit: (e: Partial<BookEvent>) => emit(ev(e)), chapter };
}

afterEach(() => vi.restoreAllMocks());

describe('chapter translation', () => {
  it('shows the first part when ready and the whole when done', async () => {
    const { bt, shown, start, emit, chapter } = setup();
    await bt.start(chapter);
    expect(start).toHaveBeenCalledWith(
      expect.objectContaining({ chapterKey: 'c1', progression: 0.3, show: 'translated' }),
    );
    expect(bt.phase).toBe('running');
    emit({ state: 'ready', done: 4, nextParagraph: 5, html: '<p>Hello</p>' });
    emit({ state: 'progress', done: 7 });
    expect(bt.percent).toBe(70);
    emit({ state: 'done', done: 10, nextParagraph: 0, html: '<p>Hello there</p>' });
    expect(bt.phase).toBe('done');
    expect(shown).toEqual(['<p>Hello</p>', '<p>Hello there</p>']);
  });

  it('keeps what was translated on a failure and says where it stopped', async () => {
    const { bt, shown, emit, chapter } = setup();
    await bt.start(chapter);
    emit({
      state: 'failed',
      done: 4,
      nextParagraph: 5,
      html: '<p>Hello</p>',
      error: { code: 'rateLimited', message: 'busy' },
    });
    expect(bt.phase).toBe('failed');
    expect(bt.upToLine).toBe('Translated up to paragraph 4');
    expect(shown).toEqual(['<p>Hello</p>']);
  });

  it('ignores events of another job and switches views through the cache', async () => {
    const { bt, shown, start, cancel, emit, chapter } = setup();
    await bt.start(chapter);
    emit({ jobId: 'other', state: 'done', html: '<p>no</p>' } as never);
    expect(shown).toEqual([]);
    await bt.setView('both');
    expect(cancel).toHaveBeenCalledWith('job-1');
    expect(start).toHaveBeenLastCalledWith(expect.objectContaining({ show: 'both' }));
    await bt.setView('original');
    expect(shown.at(-1)).toBeNull();
    expect(bt.phase).toBe('idle');
  });

  it('turns off back to the original', async () => {
    const { bt, shown, chapter } = setup();
    await bt.start(chapter);
    await bt.off();
    expect(bt.active).toBe(false);
    expect(shown.at(-1)).toBeNull();
  });
});
