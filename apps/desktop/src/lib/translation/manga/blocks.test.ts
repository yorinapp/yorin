import { describe, expect, it } from 'vitest';
import { fitBlock, letteringRoom } from './blocks';

/** Every character half the size wide. */
const mono = (s: string, size: number) => [...s].length * size * 0.5;

describe('letteringRoom', () => {
  it('is the caption inset or the text grown by fifteen percent', () => {
    const text = { x: 100, y: 100, w: 200, h: 60 };
    expect(letteringRoom(text, null, 30)).toEqual({ x: 85, y: 95.5, w: 230, h: 69 });
    const caption = { x: 80, y: 60, w: 260, h: 160 };
    expect(letteringRoom(text, caption, 30)).toEqual({ x: 87.5, y: 67.5, w: 245, h: 145 });
  });
});

describe('fitBlock', () => {
  it('keeps the original size when there is room', () => {
    const fit = fitBlock('Vratio sam se u ovaj grad.', 400, 200, 30, mono);
    expect(fit.size).toBe(30);
    expect(fit.overflow).toBe(false);
    expect(fit.lines).toEqual(['Vratio sam se u ovaj grad.']);
  });

  it('shrinks and re-wraps inside the room', () => {
    const text = 'Moja soba pre nekoliko godina …';
    const fit = fitBlock(text, 150, 120, 30, mono);
    expect(fit.size).toBeLessThan(30);
    expect(fit.size).toBeGreaterThanOrEqual(30 * 0.45);
    expect(fit.overflow).toBe(false);
    expect(fit.lines.length * fit.size * 1.12).toBeLessThanOrEqual(120);
    expect(fit.lines.every((l) => mono(l, fit.size) <= 150)).toBe(true);
    expect(fit.lines.join(' ')).toBe(text);
  });

  it('stops at nearly half the original size', () => {
    const fit = fitBlock(
      'Nije prošlo toliko dugo, ne dovoljno da zaboravim dane provedene ovde.',
      60,
      40,
      30,
      mono,
    );
    expect(fit.size).toBe(13.5);
    expect(fit.overflow).toBe(true);
  });

  it('starts at the fixed size', () => {
    expect(fitBlock('Kratko', 400, 200, 30, mono, { fixedSize: 18 }).size).toBe(18);
  });
});
