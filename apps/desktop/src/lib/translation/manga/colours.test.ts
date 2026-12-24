import { describe, expect, it } from 'vitest';
import { swatchOf } from './colours';

function fill(
  w: number,
  h: number,
  bg: [number, number, number],
  ink: [number, number, number],
  inkShare: number,
) {
  const d = new Uint8ClampedArray(w * h * 4);
  for (let i = 0; i < w * h; i++) {
    const c = i % 100 < inkShare * 100 ? ink : bg;
    d.set([...c, 255], i * 4);
  }
  return d;
}

describe('balloon colours', () => {
  it('takes the paper of a light balloon and black ink', () => {
    const s = swatchOf(fill(40, 40, [250, 248, 240], [10, 10, 10], 0.2));
    expect(s.bg).toBe('#faf8f0');
    expect(s.fg).toBe('#111111');
  });
  it('takes the dark fill of a dark balloon and light ink', () => {
    const s = swatchOf(fill(40, 40, [20, 20, 30], [240, 240, 240], 0.2));
    expect(s.bg).toBe('#14141e');
    expect(s.fg).toBe('#f5f5f5');
  });
});
