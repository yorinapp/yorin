import { describe, expect, it } from 'vitest';
import {
  clampPage,
  fitScale,
  pageFromLocator,
  pdfLocator,
  pdfProgress,
  zoomStep,
  croppedSize,
  cropRect,
  firstHitFrom,
  levelRects,
  loadBookPrefs,
  loadViewPrefs,
  matchItems,
  outlineEntries,
  pageAtOffset,
  pageFilter,
  pageTops,
  saveBookPrefs,
  saveViewPrefs,
  spreadPages,
  spreadStep,
  statusLine,
  stepHit,
  useSpread,
  visibleRect,
  FULL,
} from './pdf';

describe('PDF positions', () => {
  it('writes the locator the contract names', () => {
    expect(JSON.parse(pdfLocator('42', 7))).toEqual({ chapter: '42', page: 7 });
    expect(JSON.parse(pdfLocator('42', -3))).toEqual({ chapter: '42', page: 0 });
  });
  it('reads a saved page and keeps it inside the document', () => {
    expect(pageFromLocator('{"chapter":"1","page":4}', 10)).toBe(4);
    expect(pageFromLocator('{"chapter":"1","page":99}', 10)).toBe(9);
    expect(pageFromLocator('{"chapter":"1","page":-2}', 10)).toBe(0);
    expect(pageFromLocator(null, 10)).toBe(0);
    expect(pageFromLocator('not json', 10)).toBe(0);
    expect(pageFromLocator('{"page":"3"}', 10)).toBe(0);
    expect(pageFromLocator('{"page":3}', 0)).toBe(0);
  });
  it('counts the page being read, so the last page is the whole book', () => {
    expect(pdfProgress(0, 10)).toBeCloseTo(0.1);
    expect(pdfProgress(9, 10)).toBe(1);
    expect(pdfProgress(50, 10)).toBe(1);
    expect(pdfProgress(0, 0)).toBe(0);
    expect(clampPage(3.7, 10)).toBe(3);
  });
});

describe('PDF zoom', () => {
  it('fits the width, or the whole page', () => {
    expect(fitScale('width', 1, 600, 800, 900, 500)).toBeCloseTo(1.5);
    expect(fitScale('page', 1, 600, 800, 900, 500)).toBeCloseTo(0.625);
    expect(fitScale('page', 1, 600, 800, 300, 2000)).toBeCloseTo(0.5);
    expect(fitScale('custom', 2, 600, 800, 900, 500)).toBe(2);
  });
  it('stays in range and survives odd sizes', () => {
    expect(fitScale('width', 1, 10, 10, 10_000, 10)).toBe(5);
    expect(fitScale('width', 1, 10_000, 10, 10, 10)).toBe(0.25);
    expect(fitScale('width', 1, 0, 0, 100, 100)).toBe(1);
    expect(fitScale('custom', 9, 600, 800, 1, 1)).toBe(5);
  });
  it('steps by a quarter and stops at the ends', () => {
    expect(zoomStep(1, 1)).toBe(1.25);
    expect(zoomStep(1.25, -1)).toBe(1);
    expect(zoomStep(5, 1)).toBe(5);
    expect(zoomStep(0.25, -1)).toBe(0.25);
  });
  it('remembers the fit and zoom per book, the whole page by default', () => {
    const mem = new Map<string, string>();
    const storage = {
      getItem: (k: string) => mem.get(k) ?? null,
      setItem: (k: string, v: string) => void mem.set(k, v),
    };
    expect(loadBookPrefs(storage, 7)).toEqual({ fit: 'page', zoom: 1 });
    expect(loadBookPrefs(undefined, 7)).toEqual({ fit: 'page', zoom: 1 });
    saveBookPrefs(storage, 7, { fit: 'width', zoom: 1 });
    saveBookPrefs(storage, 8, { fit: 'custom', zoom: 2.5 });
    expect(loadBookPrefs(storage, 7).fit).toBe('width');
    expect(loadBookPrefs(storage, 8)).toEqual({ fit: 'custom', zoom: 2.5 });
    expect(loadBookPrefs(storage, 9).fit).toBe('page');
    mem.set('yorin.pdf.book.9', '{"fit":"bogus","zoom":99}');
    expect(loadBookPrefs(storage, 9)).toEqual({ fit: 'page', zoom: 5 });
    mem.set('yorin.pdf.book.9', 'not json');
    expect(loadBookPrefs(storage, 9).fit).toBe('page');
  });
  it('keeps the view settings, and repairs bad ones', () => {
    const mem = new Map<string, string>();
    const storage = {
      getItem: (k: string) => mem.get(k) ?? null,
      setItem: (k: string, v: string) => void mem.set(k, v),
    };
    expect(loadViewPrefs(storage).theme).toBe('paper');
    const v = { ...loadViewPrefs(storage), theme: 'night' as const, spread: 'on' as const, brightness: 0.8 };
    saveViewPrefs(storage, v);
    expect(loadViewPrefs(storage)).toEqual(v);
    mem.set('yorin.pdf.view', '{"theme":"neon","brightness":9,"spread":"x"}');
    const bad = loadViewPrefs(storage);
    expect([bad.theme, bad.brightness, bad.spread]).toEqual(['paper', 1.2, 'auto']);
  });
});

describe('PDF spreads', () => {
  it('shows two pages only in a wide window', () => {
    expect(useSpread('auto', 1600, 1000, 10)).toBe(true);
    expect(useSpread('auto', 1024, 700, 10)).toBe(true);
    expect(useSpread('auto', 800, 700, 10)).toBe(false);
    expect(useSpread('auto', 1000, 1000, 10)).toBe(false);
    expect(useSpread('on', 300, 900, 10)).toBe(true);
    expect(useSpread('off', 2000, 800, 10)).toBe(false);
    expect(useSpread('on', 2000, 800, 1)).toBe(false);
  });
  it('pairs pages with the cover alone, or from the first', () => {
    expect(spreadPages(0, 10, true, true)).toEqual([0]);
    expect(spreadPages(1, 10, true, true)).toEqual([1, 2]);
    expect(spreadPages(2, 10, true, true)).toEqual([1, 2]);
    expect(spreadPages(3, 10, true, true)).toEqual([3, 4]);
    expect(spreadPages(9, 10, true, true)).toEqual([9]);
    expect(spreadPages(1, 10, true, false)).toEqual([0, 1]);
    expect(spreadPages(5, 10, true, false)).toEqual([4, 5]);
    expect(spreadPages(5, 10, false, true)).toEqual([5]);
    expect(spreadPages(99, 10, true, true)).toEqual([9]);
  });
  it('steps a spread at a time and stops at the ends', () => {
    expect(spreadStep(0, 10, true, true, 'next')).toBe(1);
    expect(spreadStep(1, 10, true, true, 'next')).toBe(3);
    expect(spreadStep(3, 10, true, true, 'prev')).toBe(1);
    expect(spreadStep(1, 10, true, true, 'prev')).toBe(0);
    expect(spreadStep(0, 10, true, true, 'prev')).toBe(0);
    expect(spreadStep(9, 10, true, true, 'next')).toBe(9);
    expect(spreadStep(4, 10, false, true, 'next')).toBe(5);
  });
});

describe('PDF margins', () => {
  /** A white page of w×h with a dark block at the given pixel box. */
  function page(w: number, h: number, box?: [number, number, number, number]) {
    const d = new Uint8ClampedArray(w * h * 4).fill(255);
    if (box) {
      for (let y = box[1]; y < box[3]; y++) {
        for (let x = box[0]; x < box[2]; x++) {
          const i = (y * w + x) * 4;
          d[i] = d[i + 1] = d[i + 2] = 20;
        }
      }
    }
    return d;
  }
  it('finds the ink and pads it a little', () => {
    const r = cropRect(page(200, 300, [40, 60, 160, 240]), 200, 300);
    expect(r.x0).toBeCloseTo(0.2 - 0.015, 2);
    expect(r.x1).toBeCloseTo(0.8 + 0.015, 2);
    expect(r.y0).toBeCloseTo(0.2 - 0.015, 2);
    expect(r.y1).toBeCloseTo(0.8 + 0.015, 2);
  });
  it('keeps blank pages, full pages and lone specks whole', () => {
    expect(cropRect(page(200, 300), 200, 300)).toEqual(FULL);
    expect(cropRect(page(200, 300, [0, 0, 200, 300]), 200, 300)).toEqual(FULL);
    expect(cropRect(page(200, 300, [10, 10, 11, 11]), 200, 300)).toEqual(FULL);
    expect(cropRect(page(200, 300, [2, 2, 198, 298]), 200, 300)).toEqual(FULL);
    expect(cropRect(new Uint8ClampedArray(4), 1, 1)).toEqual(FULL);
  });
  it('makes the shown page bigger once the margins are gone', () => {
    const r = { x0: 0.2, y0: 0.1, x1: 0.8, y1: 0.9 };
    const c = croppedSize(600, 800, r);
    expect(c.w).toBeCloseTo(360);
    expect(c.h).toBeCloseTo(640);
    const plain = fitScale('page', 1, 600, 800, 900, 700);
    const trimmed = fitScale('page', 1, c.w, c.h, 900, 700);
    expect(trimmed).toBeGreaterThan(plain);
    expect(visibleRect(r, false)).toEqual(FULL);
    expect(visibleRect(undefined, true)).toEqual(FULL);
    expect(visibleRect(r, true)).toEqual(r);
  });
  it('levels the two sheets of a spread', () => {
    const out = levelRects([
      { x0: 0.1, y0: 0.2, x1: 0.9, y1: 0.8 },
      { x0: 0.2, y0: 0.1, x1: 0.7, y1: 0.9 },
    ]);
    expect(out.map((r) => [r.y0, r.y1])).toEqual([
      [0.1, 0.9],
      [0.1, 0.9],
    ]);
    expect(out[0]!.x0).toBe(0.1);
    expect(out[1]!.x1).toBe(0.7);
  });
});

describe('PDF looks and place', () => {
  it('inverts Night and Black with the hue turned back, and dims on request', () => {
    expect(pageFilter('paper', 1)).toBe('none');
    expect(pageFilter('sepia', 1)).toContain('sepia(');
    expect(pageFilter('night', 1)).toBe('invert(0.9) hue-rotate(180deg)');
    expect(pageFilter('black', 0.8)).toBe('invert(1) hue-rotate(180deg) brightness(0.80)');
    expect(pageFilter('paper', 0.1)).toBe('brightness(0.50)');
  });
  it('finds the page under a scroll offset', () => {
    const tops = pageTops([100, 200, 100], 10);
    expect(tops).toEqual([0, 110, 320]);
    expect(pageAtOffset(tops, 0)).toBe(0);
    expect(pageAtOffset(tops, 109)).toBe(0);
    expect(pageAtOffset(tops, 110)).toBe(1);
    expect(pageAtOffset(tops, 5000)).toBe(2);
    expect(pageAtOffset(tops, -20)).toBe(0);
    expect(pageAtOffset([], 10)).toBe(0);
  });
  it('writes the status line', () => {
    expect(statusLine([11], 340)).toBe('p. 12 / 340 · 3%');
    expect(statusLine([11, 12], 340)).toBe('pp. 12–13 / 340 · 3%');
    expect(statusLine([339], 340)).toBe('p. 340 / 340 · 100%');
    expect(statusLine([], 0)).toBe('');
  });
});

describe('PDF outline', () => {
  const resolve = async (d: string | unknown[]) =>
    typeof d === 'string' ? Number(d.slice(1)) : (d[0] as number);
  it('flattens the tree in reading order with depth and page', async () => {
    const out = await outlineEntries(
      [
        {
          title: ' Part  One ',
          dest: 'p0',
          items: [
            { title: 'Salt', dest: ['3'.length * 2] },
            { title: 'Rain', dest: 'p9' },
          ],
        },
        { title: 'Ledger', dest: 'p20' },
      ],
      resolve,
      30,
    );
    expect(out).toEqual([
      { title: 'Part One', page: 0, depth: 0 },
      { title: 'Salt', page: 2, depth: 1 },
      { title: 'Rain', page: 9, depth: 1 },
      { title: 'Ledger', page: 20, depth: 0 },
    ]);
  });
  it('drops entries without a page but keeps their children', async () => {
    const out = await outlineEntries(
      [
        { title: 'Heading only', dest: null, items: [{ title: 'Child', dest: 'p4' }] },
        { title: 'Past the end', dest: 'p99' },
        { title: '', dest: 'p1' },
        { title: 'Broken', dest: 'x' },
      ],
      async (d) => {
        if (d === 'x') throw new Error('bad destination');
        return resolve(d);
      },
      10,
    );
    expect(out).toEqual([{ title: 'Child', page: 4, depth: 0 }]);
    expect(await outlineEntries(null, resolve, 10)).toEqual([]);
  });
});

describe('PDF search', () => {
  it('matches items ignoring case and accents, and short queries', () => {
    const items = ['The Salt Pan', 'rakes', 'Café salé', ''];
    expect(matchItems(items, 'salt')).toEqual([0]);
    expect(matchItems(items, 'cafe')).toEqual([2]);
    expect(matchItems(items, 'SAL')).toEqual([0, 2]);
    expect(matchItems(items, 's')).toEqual([]);
    expect(matchItems(items, '   ')).toEqual([]);
  });
  it('steps through hits, wrapping, and starts near the reader', () => {
    const hits = [
      { page: 1, item: 0 },
      { page: 4, item: 2 },
      { page: 9, item: 1 },
    ];
    expect(stepHit(hits, -1, 1)).toBe(0);
    expect(stepHit(hits, -1, -1)).toBe(2);
    expect(stepHit(hits, 2, 1)).toBe(0);
    expect(stepHit(hits, 0, -1)).toBe(2);
    expect(stepHit([], 0, 1)).toBe(-1);
    expect(firstHitFrom(hits, 3)).toBe(1);
    expect(firstHitFrom(hits, 10)).toBe(0);
    expect(firstHitFrom([], 0)).toBe(-1);
  });
});
