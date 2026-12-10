import { describe, expect, it } from 'vitest';
import { fromBook, segments, ticks, toBook } from './scrub';

const chapters = [
  { id: 1, name: 'One' },
  { id: 2, name: 'Two' },
  { id: 3, name: 'Three' },
];

describe('scrubber arithmetic', () => {
  const segs = segments(chapters, (id) => ({ 1: 1000, 3: 3000 })[id as 1 | 3], 2000);
  it('lays chapters by words, unknown ones by the fallback', () => {
    expect(segs.map((s) => [s.start, s.end])).toEqual([
      [0, 1 / 6],
      [1 / 6, 2 / 6 + 1 / 6],
      [0.5, 1],
    ]);
  });
  it('maps a place in a chapter to the book and back', () => {
    const v = toBook(segs, 2, 0.5);
    expect(v).toBeCloseTo(1 / 6 + 1 / 6, 6);
    const back = fromBook(segs, v)!;
    expect(back.segment.id).toBe(2);
    expect(back.inChapter).toBeCloseTo(0.5, 6);
  });
  it('clamps and handles the ends and an empty book', () => {
    expect(fromBook(segs, 1)!.segment.id).toBe(3);
    expect(fromBook(segs, 1)!.inChapter).toBe(1);
    expect(fromBook(segs, -3)!.segment.id).toBe(1);
    expect(fromBook([], 0.5)).toBeNull();
    expect(toBook(segs, 99, 0.5)).toBe(0);
  });
  it('thins ticks that would touch', () => {
    const many = segments(
      Array.from({ length: 400 }, (_, i) => ({ id: i, name: String(i) })),
      () => 1,
      1,
    );
    expect(ticks(many).length).toBeLessThan(200);
    expect(ticks(segs)).toEqual([1 / 6, 0.5]);
  });
});
