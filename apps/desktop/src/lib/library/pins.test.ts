import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { categoriesIn, pinLabel, pinnedFirst, pinsSelection, section } from './pins';

const cases = JSON.parse(
  readFileSync(resolve(process.cwd(), '../../contracts/fixtures/library/cases.json'), 'utf8'),
);

describe('library pins (contracts/fixtures/library/cases.json)', () => {
  it('pinnedFirst', () => {
    for (const c of cases.pinnedFirst as {
      name: string;
      items: { id: string; pinnedAt: number }[];
      expect: string[];
    }[]) {
      expect(
        pinnedFirst(c.items, (i) => i.pinnedAt).map((i) => i.id),
        c.name,
      ).toEqual(c.expect);
    }
  });

  it('section', () => {
    for (const [raw, expected] of cases.section as [string | null, string | null][]) {
      expect(section(raw), String(raw)).toBe(expected);
    }
  });

  it('categoriesIn', () => {
    for (const c of cases.categoriesIn as {
      name: string;
      categories: { name: string; section: string | null }[];
      expect: { anime: string[]; movies: string[] };
    }[]) {
      expect(
        categoriesIn(c.categories, 'anime').map((x) => x.name),
        c.name,
      ).toEqual(c.expect.anime);
      expect(
        categoriesIn(c.categories, 'movies').map((x) => x.name),
        c.name,
      ).toEqual(c.expect.movies);
    }
  });
});

describe('pin action for a selection', () => {
  const p = (at: number) => ({ at });
  it('pins unless all are pinned', () => {
    expect(pinsSelection([p(5), p(0)], (i) => i.at)).toBe(true);
    expect(pinsSelection([p(5), p(9)], (i) => i.at)).toBe(false);
    expect(pinsSelection([p(0)], (i) => i.at)).toBe(true);
    expect(pinLabel(true)).toBe('Pin to top');
    expect(pinLabel(false)).toBe('Unpin');
  });
});
