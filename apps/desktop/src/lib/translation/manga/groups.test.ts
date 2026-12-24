import { describe, expect, it } from 'vitest';
import { groupByBalloon, lineBalloon } from './groups';
import type { Rect, Region, RGB } from './ink';

const WHITE: RGB = [255, 255, 255];
const BLACK: RGB = [0, 0, 0];
const GREY: RGB = [150, 150, 150];

function page(w: number, h: number, paint: (x: number, y: number) => RGB): Region {
  const data = new Uint8ClampedArray(w * h * 4);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) data.set([...paint(x, y), 255], (y * w + x) * 4);
  return { x: 0, y: 0, width: w, height: h, data };
}

describe('groupByBalloon', () => {
  // Two rectangular balloons sharing a wall at x = 150.
  const img = page(300, 160, (x, y) => {
    if (y < 20 || y > 140) return GREY;
    if (Math.abs(x - 150) <= 1) return BLACK;
    if (x < 20 || x > 280) return GREY;
    return WHITE;
  });
  const a: Rect = { x: 90, y: 60, w: 50, h: 12 };
  const b: Rect = { x: 160, y: 60, w: 50, h: 12 };
  const c: Rect = { x: 90, y: 78, w: 50, h: 12 };

  it('separates lines in touching balloons', () => {
    const g = groupByBalloon([a, b, c], (i) => lineBalloon(img, [a, b, c][i]!));
    expect(g[0]).not.toBe(g[1]);
    expect(g[0]).toBe(g[2]);
  });

  it('keeps lines of one balloon together', () => {
    const g = groupByBalloon([a, c], (i) => lineBalloon(img, [a, c][i]!));
    expect(g[0]).toBe(g[1]);
  });

  it('keeps lines with no balloon together, and a lone line apart', () => {
    const g = groupByBalloon([a, c, { x: 280, y: 700, w: 40, h: 12 }], () => null);
    expect(g[0]).toBe(g[1]);
    expect(g[2]).not.toBe(g[0]);
  });

  it('puts a line with no balloon into the balloon it sits in', () => {
    const inside: Rect = { x: 20, y: 20, w: 130, h: 120 };
    const g = groupByBalloon([a, c], (i) => (i === 0 ? inside : null));
    expect(g[0]).toBe(g[1]);
  });

  it('cuts a joined two-lobe balloon where the centring axis jumps, not left-aligned text', () => {
    const inside: Rect = { x: 0, y: 0, w: 300, h: 200 };
    const boxes: Rect[] = [
      { x: 20, y: 100, w: 60, h: 12 },
      { x: 25, y: 114, w: 50, h: 12 },
      { x: 150, y: 30, w: 60, h: 12 },
      { x: 155, y: 44, w: 50, h: 12 },
    ];
    // top to bottom: the upper-right lobe's lines first
    const g = groupByBalloon(boxes, () => inside);
    expect(g[2]).toBe(g[3]);
    expect(g[0]).toBe(g[1]);
    expect(g[0]).not.toBe(g[2]);
    const narration: Rect[] = [
      { x: 20, y: 20, w: 100, h: 12 },
      { x: 20, y: 34, w: 60, h: 12 },
      { x: 20, y: 48, w: 80, h: 12 },
    ];
    const n = groupByBalloon(narration, () => inside);
    expect(new Set(n).size).toBe(1);
  });
});
