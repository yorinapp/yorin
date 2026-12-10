import { describe, expect, it } from 'vitest';
import { BookSearch, hitsIn } from './bookSearch';

const chapters = [
  { id: 1, name: 'One', downloaded: true },
  { id: 2, name: 'Two', downloaded: false },
  { id: 3, name: 'Three', downloaded: true },
];
const html: Record<number, string> = {
  1: '<p>The harbour was quiet.</p><p>A bell rang over the harbour.</p>',
  2: '<p>Nothing here.</p>',
  3: '<p>Back at the Harbour again.</p>',
};

describe('book search', () => {
  it("finds hits with context in the reader's offsets", () => {
    const hits = hitsIn([{ index: 0, tag: 'p', text: 'The harbour was quiet.' }], 'HARBOUR');
    expect(hits).toEqual([
      { block: 0, start: 4, end: 11, before: 'The ', hit: 'harbour', after: ' was quiet.' },
    ]);
  });
  it('scopes a web novel to downloaded chapters plus the open one', () => {
    expect(BookSearch.scope(chapters, false, null).map((c) => c.id)).toEqual([1, 3]);
    expect(BookSearch.scope(chapters, false, 2).map((c) => c.id)).toEqual([1, 2, 3]);
    expect(BookSearch.scope(chapters, true, null).length).toBe(3);
  });
  it('searches chapters in order, skipping those without hits, and reuses what it fetched', async () => {
    let fetched = 0;
    const s = new BookSearch(async (id) => {
      fetched++;
      return { html: html[id]!, baseUrl: null };
    });
    s.seed(1, html[1]!, null);
    const got: string[] = [];
    const failed = await s.run(chapters, 'harbour', (r) => r && got.push(`${r.name}:${r.hits.length}`));
    expect(failed).toBe(0);
    expect(got).toEqual(['One:2', 'Three:1']);
    expect(fetched).toBe(2);
    await s.run(chapters, 'bell', () => {});
    expect(fetched).toBe(2);
  });
  it('counts chapters it could not read and ignores one-letter queries', async () => {
    const s = new BookSearch(async (id) => {
      if (id === 2) throw new Error('offline');
      return { html: html[id]!, baseUrl: null };
    });
    expect(await s.run(chapters, 'harbour', () => {})).toBe(1);
    let called = false;
    await s.run(chapters, 'h', () => (called = true));
    expect(called).toBe(false);
  });
});
