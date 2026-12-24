import { describe, expect, it } from 'vitest';
import type { Rect, Region, RGB } from './ink';
import { planBalloon } from './ink';
import { captionBox, cover, flatPatch, roundedPatch, smooth, textured, typicalTexture } from './tone';

function image(w: number, h: number, paint: (x: number, y: number) => RGB): Region {
  const data = new Uint8ClampedArray(w * h * 4);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) data.set([...paint(x, y), 255], (y * w + x) * 4);
  return { x: 0, y: 0, width: w, height: h, data };
}
const BLACK: RGB = [0, 0, 0];
const WHITE: RGB = [255, 255, 255];
const within = (x: number, y: number, r: Rect) => x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;

/** 1 inside a black dot of a staggered 5 px grid whose radius is `radius(t)`, t = 0 at the box top to 1 at the bottom. */
function dot(x: number, y: number, box: Rect, radius: (t: number) => number): boolean {
  const row = Math.round((y - box.y) / 5);
  const cy = box.y + row * 5;
  const shift = row % 2 ? 2.5 : 0;
  const cx = box.x + Math.round((x - box.x - shift) / 5) * 5 + shift;
  const r = radius((cy - box.y) / box.h);
  return (x - cx) ** 2 + (y - cy) ** 2 <= r * r;
}

const BOX: Rect = { x: 100, y: 60, w: 200, h: 160 };
const LINES: Rect[] = [
  { x: 140, y: 100, w: 120, h: 24 },
  { x: 150, y: 130, w: 100, h: 24 },
];

/** A halftone box with black letters (bars) in a white outline, on white paper, 400 x 300. */
function page(radius: (t: number) => number = () => 1.9, withBox = true) {
  const letter = (x: number, y: number) =>
    LINES.some((l) => within(x, y, l) && (x - l.x) % 8 < 5 && y - l.y > 3 && y - l.y < 21);
  const near = (x: number, y: number, n: number) => {
    for (let dy = -n; dy <= n; dy++) for (let dx = -n; dx <= n; dx++) if (letter(x + dx, y + dy)) return true;
    return false;
  };
  return image(400, 300, (x, y) => {
    if (letter(x, y)) return BLACK;
    if (near(x, y, 3)) return WHITE;
    if (withBox && within(x, y, BOX)) return dot(x, y, BOX, radius) ? BLACK : WHITE;
    return WHITE;
  });
}

describe('textured', () => {
  it('is true on halftone and false on paper or a flat grey', () => {
    expect(textured(page(), LINES[0]!, 24, LINES)).toBe(true);
    expect(textured(page(undefined, false), LINES[0]!, 24, LINES)).toBe(false);
    const flat = image(400, 300, () => [140, 140, 140]);
    expect(textured(flat, LINES[0]!, 24, [])).toBe(false);
  });
});

describe('captionBox', () => {
  const close = (b: Rect | null, want: Rect, tol = 6) => {
    expect(b).not.toBeNull();
    expect(Math.abs(b!.x - want.x)).toBeLessThanOrEqual(tol);
    expect(Math.abs(b!.y - want.y)).toBeLessThanOrEqual(tol);
    expect(Math.abs(b!.x + b!.w - want.x - want.w)).toBeLessThanOrEqual(tol);
    expect(Math.abs(b!.y + b!.h - want.y - want.h)).toBeLessThanOrEqual(tol);
  };

  it('finds the straight edges of a flat halftone box', () => {
    close(captionBox(page(), LINES[0]!, 24, LINES), BOX);
  });

  it('follows a tone that darkens towards the bottom', () => {
    close(
      captionBox(
        page((t) => 1.6 + 0.8 * t),
        LINES[1]!,
        24,
        LINES,
      ),
      BOX,
    );
  });

  it('is null on plain paper', () => {
    expect(captionBox(page(undefined, false), LINES[0]!, 24, LINES)).toBeNull();
  });
});

describe('cover', () => {
  it('lays the tone flat over the whole box and reads black letters with a white outline', () => {
    const reg = page();
    const out = cover(reg, LINES, BOX, 24, 3, []);
    expect(out).not.toBeNull();
    const { patch, look } = out!;
    // Inside the box (inset 2 px) everything is covered, with one grey per row: no dots, no streaks.
    const at = (x: number, y: number) => {
      const i = ((y - patch.y) * patch.width + (x - patch.x)) * 4;
      return [...patch.data.subarray(i, i + 4)];
    };
    for (const y of [70, 110, 140, 200]) {
      const first = at(120, y);
      expect(first[3]).toBe(255);
      for (const x of [105, 150, 200, 250, 295]) expect(at(x, y)).toEqual(first);
    }
    // Halftone of dots of radius 1.9 on a 5 px grid is about 45% grey.
    const grey = at(120, 150)[0]!;
    expect(grey).toBeGreaterThan(110);
    expect(grey).toBeLessThan(200);
    // Outside the box nothing is touched.
    expect(patch.x).toBeGreaterThanOrEqual(BOX.x - 2);
    expect(patch.x + patch.width).toBeLessThanOrEqual(BOX.x + BOX.w + 2);
    expect(look).not.toBeNull();
    expect(look!.text[0]).toBeLessThan(60);
    expect(look!.stroke).not.toBeNull();
    expect(look!.stroke!.color[0]).toBeGreaterThan(200);
  });

  it('is null on plain paper without a box', () => {
    expect(cover(page(undefined, false), LINES, null, 24, 3, [])).toBeNull();
  });
});

describe('item 22', () => {
  it('measures the median texture: paper is smooth, halftone is not, a few letter edges do not count', () => {
    expect(smooth(page(undefined, false), LINES[0]!, 24, LINES)).toBe(true);
    expect(smooth(page(), LINES[0]!, 24, LINES)).toBe(false);
    expect(typicalTexture(page(undefined, false), LINES[0]!, 24, LINES)).toBeLessThan(0.01);
  });

  it('needs all four edges for a caption box', () => {
    // A box wider than the reach: the right side never meets an edge, so there is no box.
    const wide: Rect = { x: 0, y: 60, w: 400, h: 160 };
    const img = image(400, 300, (x, y) => (within(x, y, wide) && dot(x, y, wide, () => 1.9) ? BLACK : WHITE));
    expect(captionBox(img, LINES[0]!, 24, LINES)).toBeNull();
  });

  it('lays one flat rounded patch in the colour around the text, never smeared', () => {
    const f = flatPatch(page(), LINES, 24, LINES);
    expect(f).not.toBeNull();
    expect(f!.rect.x).toBeLessThan(LINES[0]!.x);
    const p = roundedPatch(f!.rect, f!.color, 24 * 0.2);
    const mid = (Math.floor(p.height / 2) * p.width + Math.floor(p.width / 2)) * 4;
    expect([...p.data.subarray(mid, mid + 3)]).toEqual(f!.color.map((c) => Math.round(c)));
    expect(p.data[3]).toBe(0);
  });
});

describe('item 22b', () => {
  it('gives outlined text walled into its own box on page-wide tone the flat patch, not a repair', () => {
    const text: Rect = { x: 150, y: 120, w: 100, h: 24 };
    const wall = { x: text.x - 3, y: text.y - 3, w: text.w + 6, h: text.h + 6 };
    const full: Rect = { x: 0, y: 0, w: 400, h: 300 };
    // Tone everywhere; the text sits in a white box (its outline) just 3 px bigger than the text.
    const edge = { x: wall.x - 2, y: wall.y - 2, w: wall.w + 4, h: wall.h + 4 };
    const reg = image(400, 300, (x, y) => {
      if (within(x, y, wall))
        return (x - text.x) % 8 < 5 && y - text.y > 3 && y - text.y < 21 ? BLACK : WHITE;
      if (within(x, y, edge)) return BLACK;
      return dot(x, y, full, () => 1.9) ? BLACK : WHITE;
    });
    const plan = planBalloon(reg, {
      text,
      lines: [text],
      usualThickness: 0,
      skipEffects: false,
      page: { width: 400, height: 300 },
    });
    expect(plan.skip).toBe(false);
    if (plan.skip) return;
    expect(plan.closed).toBe(false);
    expect(plan.block).toBe(true);
    expect(plan.coverColor).not.toBeNull();
  });
});
