import { describe, expect, it } from 'vitest';
import {
  balloonInterior,
  chooseInk,
  crop,
  inkLook,
  inkMask,
  isGradient,
  placeAround,
  placeInside,
  planBalloon,
  repair,
  sampleFill,
  windowFor,
  type Rect,
  type Region,
  type RGB,
} from './ink';

function image(w: number, h: number, paint: (x: number, y: number) => RGB): Region {
  const data = new Uint8ClampedArray(w * h * 4);
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const [r, g, b] = paint(x, y);
      data.set([r, g, b, 255], (y * w + x) * 4);
    }
  return { x: 0, y: 0, width: w, height: h, data };
}
const at = (r: Region, x: number, y: number): RGB => {
  const i = ((y - r.y) * r.width + (x - r.x)) * 4;
  return [r.data[i]!, r.data[i + 1]!, r.data[i + 2]!];
};
const within = (x: number, y: number, r: Rect) => x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h;

const SKY: RGB = [90, 140, 200];
const PINK: RGB = [250, 205, 215];
const RED: RGB = [120, 20, 30];
const BLACK: RGB = [0, 0, 0];
const WHITE: RGB = [255, 255, 255];
const BLUE: RGB = [60, 90, 170];

/** A pink ellipse balloon with a black outline and dark red text, on sky, 300 x 200. */
function balloon(opts: { leak?: boolean } = {}) {
  const text: Rect = { x: 120, y: 90, w: 60, h: 20 };
  const img = image(300, 200, (x, y) => {
    const e = ((x - 150) / 80) ** 2 + ((y - 100) / 50) ** 2;
    if (within(x, y, text) && (x + y) % 4 < 2) return RED;
    if (opts.leak && Math.abs(y - 100) < 3 && x > 225) return PINK; // a gap in the wall to the sky
    if (e <= 1) return PINK;
    if (e <= 1.18) return BLACK;
    return SKY;
  });
  return { img, text };
}

describe('sampleFill', () => {
  it('takes the colour around a box', () => {
    const { img, text } = balloon();
    expect(sampleFill(img, text)).toEqual(PINK);
  });
});

describe('balloonInterior', () => {
  it('finds a closed balloon and its shape', () => {
    const { img, text } = balloon();
    const inside = balloonInterior(img, text, PINK);
    expect(inside).not.toBeNull();
    expect(inside!.round).toBe(true);
    expect(inside!.rect.w).toBeGreaterThan(130);
    expect(inside!.rect.w).toBeLessThan(165);
    // a row near the top is narrower than the middle one
    const mid = inside!.spans[100 - inside!.top]!;
    const top = inside!.spans[56 - inside!.top]!;
    expect(mid[1] - mid[0]).toBeGreaterThan(top[1] - top[0] + 40);
  });

  it('rejects a flood that leaks to the window edge (sky, a band across the page)', () => {
    const { img, text } = balloon({ leak: true });
    const sky = balloonInterior(img, text, PINK);
    expect(sky).toBeNull();
    // and a text box on open sky
    expect(balloonInterior(img, { x: 10, y: 10, w: 60, h: 20 }, SKY)).toBeNull();
  });

  it('rejects an area much bigger than the text', () => {
    const img = image(400, 400, (x, y) => (x > 20 && x < 380 && y > 20 && y < 380 ? PINK : BLACK));
    expect(balloonInterior(img, { x: 190, y: 190, w: 20, h: 10 }, PINK)).toBeNull();
  });

  it('calls a rectangle narration, not round', () => {
    const img = image(300, 200, (x, y) =>
      x > 60 && x < 240 && y > 70 && y < 130 ? PINK : x > 55 && x < 245 && y > 65 && y < 135 ? BLACK : SKY,
    );
    const inside = balloonInterior(img, { x: 100, y: 90, w: 100, h: 20 }, PINK);
    expect(inside?.round).toBe(false);
  });
});

describe('isGradient', () => {
  const box: Rect = { x: 20, y: 20, w: 100, h: 100 };
  it('detects a vertical gradient', () => {
    const img = image(140, 140, (_x, y) => [30 + y, 30 + y, 90 + y]);
    expect(isGradient(img, box)).toBe(true);
  });
  it('does not call a flat colour a gradient', () => {
    const img = image(140, 140, () => PINK);
    expect(isGradient(img, box)).toBe(false);
  });
});

describe('ink', () => {
  /** White letters with a black outline on a blue box: letters 2 wide inside a 2 px outline. */
  function lettered() {
    const line: Rect = { x: 10, y: 10, w: 40, h: 14 };
    const img = image(60, 34, (x, y) => {
      if (!within(x, y, { x: 14, y: 14, w: 32, h: 6 })) return BLUE;
      const core = within(x, y, { x: 16, y: 16, w: 28, h: 2 });
      return core ? WHITE : BLACK;
    });
    return { img, line };
  }

  it('masks the letters and their outline, not the balloon', () => {
    const { img, line } = lettered();
    const mask = inkMask(img, [line], img);
    expect(mask[16 * 60 + 20]).toBe(1);
    expect(mask[14 * 60 + 20]).toBe(1);
    expect(mask[2 * 60 + 2]).toBe(0);
  });

  it('finds white letters with a black outline', () => {
    const { img, line } = lettered();
    const look = inkLook(img, inkMask(img, [line], img), BLUE);
    expect(look?.text).toEqual(WHITE);
    expect(look?.stroke?.color).toEqual(BLACK);
    expect(look!.stroke!.width).toBeGreaterThanOrEqual(1);
    expect(look!.stroke!.width).toBeLessThanOrEqual(6);
  });

  it('finds a single colour without an outline', () => {
    const line: Rect = { x: 5, y: 5, w: 30, h: 10 };
    const img = image(40, 20, (x, y) => (within(x, y, { x: 8, y: 8, w: 24, h: 4 }) ? RED : PINK));
    const look = inkLook(img, inkMask(img, [line], img), PINK);
    expect(look?.text).toEqual(RED);
    expect(look?.stroke).toBeNull();
  });

  it('letters in the original colour only when it reads, else black or white', () => {
    expect(chooseInk({ text: RED, stroke: null }, PINK, 20).color).toEqual(RED);
    expect(chooseInk({ text: [240, 200, 210], stroke: null }, PINK, 20).color).toEqual(BLACK);
    expect(chooseInk(null, [20, 20, 40], 20).color).toEqual(WHITE);
    const out = chooseInk({ text: WHITE, stroke: { color: BLACK, width: 2 } }, SKY, 20);
    expect(out.color).toEqual(WHITE);
    expect(out.stroke!.em).toBeGreaterThanOrEqual(0.03);
  });
});

describe('repair', () => {
  it('keeps a vertical gradient under the letters', () => {
    const grad = (y: number): RGB => [40 + y, 40 + y, 100 + y];
    const img = image(60, 60, (x, y) => (within(x, y, { x: 20, y: 25, w: 20, h: 6 }) ? WHITE : grad(y)));
    const mask = inkMask(img, [{ x: 20, y: 25, w: 20, h: 6 }], img);
    repair(img, mask, 2);
    for (const y of [23, 26, 28, 30, 33]) {
      const [r] = at(img, 30, y);
      expect(Math.abs(r - (40 + y))).toBeLessThanOrEqual(6);
    }
    // away from the letters nothing changed
    expect(at(img, 5, 5)).toEqual(grad(5));
  });

  it('leaves a region without letters alone', () => {
    const img = image(20, 20, () => PINK);
    const before = Uint8ClampedArray.from(img.data);
    repair(img, new Uint8Array(400), 2);
    expect(img.data).toEqual(before);
  });
});

describe('planBalloon', () => {
  const page = { width: 300, height: 200 };
  const run = (img: Region, text: Rect, extra: Partial<Parameters<typeof planBalloon>[1]> = {}) => {
    const w = windowFor(text, page);
    return planBalloon(crop(img, w)!, {
      text,
      lines: [],
      usualThickness: 0,
      skipEffects: true,
      page,
      ...extra,
    });
  };

  it('fills a flat closed balloon in its own shape', () => {
    const { img, text } = balloon();
    const plan = run(img, text, { lines: [text] });
    expect(plan.skip).toBe(false);
    if (plan.skip) return;
    expect(plan.closed).toBe(true);
    expect(plan.fill).toEqual(PINK);
    expect(plan.look?.text).toEqual(RED);
    expect(plan.narration).toBe(false);
    const p = plan.patch!;
    expect(at(p, 150, 100)).toEqual(PINK);
    const i = ((100 - p.y) * p.width + (150 - p.x)) * 4;
    expect(p.data[i + 3]).toBe(255);
    // the outline stays: nothing painted at a corner outside the ellipse
    expect(p.data[3]).toBe(0);
  });

  it('repairs, and paints no box, on art where nothing closes', () => {
    const img = image(300, 200, (x, y) =>
      within(x, y, { x: 100, y: 90, w: 80, h: 20 }) && (x + y) % 5 < 2 ? WHITE : [60 + y / 2, 90, 120],
    );
    const text: Rect = { x: 100, y: 90, w: 80, h: 20 };
    const plan = run(img, text, { lines: [text] });
    if (plan.skip) throw new Error('skipped');
    expect(plan.closed).toBe(false);
    // the picture's gradient survives where the letters were
    const [r] = at(plan.patch!, 140, 100);
    expect(Math.abs(r - (60 + 100 / 2))).toBeLessThanOrEqual(8);
    expect(plan.box.w).toBeLessThan(text.w * 1.3);
  });

  it('leaves a sound effect as drawn', () => {
    const img = image(300, 200, (x, y) =>
      within(x, y, { x: 60, y: 60, w: 160, h: 80 }) && (x + y) % 6 < 3 ? WHITE : SKY,
    );
    const text: Rect = { x: 60, y: 60, w: 160, h: 80 };
    expect(run(img, text, { lines: [text], usualThickness: 20 }).skip).toBe(true);
    expect(run(img, text, { lines: [text], usualThickness: 20, skipEffects: false }).skip).toBe(false);
    expect(run(img, text, { lines: [text], usualThickness: 70 }).skip).toBe(false);
  });
});

describe('placement', () => {
  it('centres on the original text, not the balloon middle', () => {
    const text: Rect = { x: 20, y: 100, w: 60, h: 20 };
    const p = placeAround(text, { x: 14, y: 94, w: 72, h: 32 }, { x: 0, y: 0, w: 300, h: 200 });
    expect(p.x + p.w / 2).toBeCloseTo(50, 5);
    expect(p.y + p.h / 2).toBeCloseTo(110, 5);
  });

  it('shrinks until inside the real outline', () => {
    // a balloon that is a left blob (x < 100) joined by a thin neck to a right one
    const spans: ([number, number] | null)[] = [];
    for (let y = 0; y < 100; y++) spans.push([0, y >= 40 && y < 60 ? 200 : 100]);
    const inside = { rect: { x: 0, y: 0, w: 200, h: 100 }, round: true, spans, top: 0 };
    const text: Rect = { x: 60, y: 10, w: 30, h: 10 };
    const p = placeInside(text, { x: 55, y: 6, w: 40, h: 18 }, inside.rect, inside);
    expect(p.x + p.w).toBeLessThanOrEqual(100.01);
  });
});

describe('text touching its outline', () => {
  const page = { width: 300, height: 200 };
  // A white ellipse balloon with a black outline whose text runs over the outline at the left.
  const overrun = (fillBalloon: (x: number, y: number) => RGB) => {
    const text: Rect = { x: 52, y: 85, w: 110, h: 30 };
    const img = image(300, 200, (x, y) => {
      const e = ((x - 150) / 95) ** 2 + ((y - 100) / 70) ** 2;
      if (within(x, y, text) && (x + y) % 4 < 2) return BLACK;
      if (e <= 1) return fillBalloon(x, y);
      if (e <= 1.1) return BLACK;
      return SKY;
    });
    return { img, text };
  };
  const run = (img: Region, text: Rect) =>
    planBalloon(crop(img, windowFor(text, page))!, {
      text,
      lines: [text],
      usualThickness: 0,
      skipEffects: true,
      page,
    });

  it('still finds the closed balloon and leaves the outline alone', () => {
    const { img, text } = overrun(() => WHITE);
    const plan = run(img, text);
    if (plan.skip) throw new Error('skipped');
    expect(plan.closed).toBe(true);
    const p = plan.patch!;
    // the outline pixel at the left of the ellipse is not painted
    const i = ((100 - p.y) * p.width + (55 - p.x)) * 4;
    expect(p.data[i + 3] === 0 || p.x > 55).toBe(true);
  });

  it('keeps the outline out of the ink on a gradient balloon', () => {
    const { img, text } = overrun((_x, y) => [60 + y / 2, 60 + y / 2, 160]);
    const plan = run(img, text);
    if (plan.skip) throw new Error('skipped');
    expect(plan.closed).toBe(true);
    // the repaired patch does not reach the outline: its black stays out of the cleared pixels
    const p = plan.patch!;
    const at0 = (x: number, y: number) => ((y - p.y) * p.width + (x - p.x)) * 4;
    const outlineX = 55;
    if (outlineX >= p.x && outlineX < p.x + p.width) {
      expect(p.data[at0(outlineX, 100)]).toBeLessThan(30);
    }
  });
});
