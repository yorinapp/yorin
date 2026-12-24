/**
 * The pixel side of manga lettering (a port of the iOS `MangaInk`/`MangaLettering`): where the original letters are,
 * what they look like (colour, outline), the balloon they sit in (a flood fill that must be closed), and the picture
 * under the letters repaired so gradients and art carry on. Pure functions on RGBA regions, no canvas: the tests run
 * them on small synthetic images. All rectangles are page pixels.
 */
import { letteringRoom } from './blocks';
import { cover as toneCover, flatPatch, freeRoom, plainInside, roundedPatch, smooth } from './tone';

export type Rect = { x: number; y: number; w: number; h: number };
export type RGB = [number, number, number];

/** RGBA bytes of the page area `x, y, width, height` (page pixels), origin top left. */
export type Region = { x: number; y: number; width: number; height: number; data: Uint8ClampedArray };

export type Look = {
  text: RGB;
  /** The outline's colour and width in page pixels, when the original letters are outlined. */
  stroke: { color: RGB; width: number } | null;
};

export type Interior = {
  rect: Rect;
  /** Not a rectangle (a speech balloon rather than a narration box). */
  round: boolean;
  /** Per page row of `rect` (index 0 = `rect`'s first integral row): the span [from, to) of the balloon, or null. */
  spans: ([number, number] | null)[];
  top: number;
};

export const luma = ([r, g, b]: RGB) => (0.299 * r + 0.587 * g + 0.114 * b) / 255;
const dist = (a: RGB, b: RGB) => Math.abs(a[0] - b[0]) + Math.abs(a[1] - b[1]) + Math.abs(a[2] - b[2]);

export const inset = (r: Rect, dx: number, dy: number): Rect => ({
  x: r.x + dx,
  y: r.y + dy,
  w: r.w - 2 * dx,
  h: r.h - 2 * dy,
});
export function intersect(a: Rect, b: Rect): Rect {
  const x = Math.max(a.x, b.x);
  const y = Math.max(a.y, b.y);
  return {
    x,
    y,
    w: Math.max(0, Math.min(a.x + a.w, b.x + b.w) - x),
    h: Math.max(0, Math.min(a.y + a.h, b.y + b.h) - y),
  };
}
export function union(a: Rect, b: Rect): Rect {
  const x = Math.min(a.x, b.x);
  const y = Math.min(a.y, b.y);
  return { x, y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y };
}
const integral = (r: Rect): Rect => {
  const x = Math.floor(r.x);
  const y = Math.floor(r.y);
  return { x, y, w: Math.ceil(r.x + r.w) - x, h: Math.ceil(r.y + r.h) - y };
};
const contains = (a: Rect, b: Rect) =>
  b.x >= a.x && b.y >= a.y && b.x + b.w <= a.x + a.w && b.y + b.h <= a.y + a.h;
/**
 * Whether the balloon holds the text. Original text often touches or overhangs its own outline (OCR boxes are loose),
 * so a box mostly inside (over 80% of its area) counts: the area is closed all the same.
 */
const holds = (balloon: Rect, text: Rect) => {
  if (contains(balloon, inset(text, 2, 2))) return true;
  const shared = intersect(balloon, text);
  return shared.w * shared.h >= 0.8 * text.w * text.h;
};
const bounds = (r: Region): Rect => ({ x: r.x, y: r.y, w: r.width, h: r.height });

function rgbAt(r: Region, px: number, py: number): RGB {
  const i = ((py - r.y) * r.width + (px - r.x)) * 4;
  return [r.data[i]!, r.data[i + 1]!, r.data[i + 2]!];
}

/** The area around a balloon's text that the balloon test looks at (page size clips it). */
export function windowFor(text: Rect, page: { width: number; height: number }): Rect {
  const grow = Math.max(Math.max(text.w, text.h) * 2.5, 160);
  return integral(intersect(inset(text, -grow, -grow), { x: 0, y: 0, w: page.width, h: page.height }));
}

/** The balloon's own colour: the median of a thin ring just outside the box. */
export function sampleFill(reg: Region, around: Rect): RGB {
  const ring = integral(intersect(inset(around, -5, -5), bounds(reg)));
  if (ring.w <= 2 || ring.h <= 2) return [255, 255, 255];
  const w = Math.min(ring.w, 24);
  const h = Math.min(ring.h, 24);
  const samples: { l: number; c: RGB }[] = [];
  for (let gy = 0; gy < h; gy++)
    for (let gx = 0; gx < w; gx++) {
      if (!(gx === 0 || gy === 0 || gx === w - 1 || gy === h - 1)) continue;
      const c = rgbAt(
        reg,
        ring.x + Math.floor(((gx + 0.5) * ring.w) / w),
        ring.y + Math.floor(((gy + 0.5) * ring.h) / h),
      );
      samples.push({ l: luma(c), c });
    }
  samples.sort((a, b) => a.l - b.l);
  return samples[Math.floor(samples.length / 2)]!.c;
}

/**
 * The inside of the balloon the text sits in: the connected area of the balloon's own colour around the text, found by
 * flood fill from the text box (glyphs and the outline block it). `reg` is the whole search window. `null` when the
 * area is not a closed balloon: it reaches the window or page edge (sky, a wall, a panel background: filling it would
 * paint a band across the page), or is far bigger than the text.
 */
export function balloonInterior(reg: Region, text: Rect, fill: RGB): Interior | null {
  const win = bounds(reg);
  if (win.w <= 8 || win.h <= 8) return null;
  const scale = Math.min(1, 480 / Math.max(win.w, win.h));
  const w = Math.max(8, Math.floor(win.w * scale));
  const h = Math.max(8, Math.floor(win.h * scale));
  const sx = w / win.w;
  const sy = h / win.h;
  // Area-averaged downscale, so a thin outline survives.
  const px = new Uint8Array(w * h);
  for (let y = 0; y < h; y++) {
    const y0 = Math.floor(y / sy);
    const y1 = Math.max(y0 + 1, Math.min(reg.height, Math.floor((y + 1) / sy)));
    for (let x = 0; x < w; x++) {
      const x0 = Math.floor(x / sx);
      const x1 = Math.max(x0 + 1, Math.min(reg.width, Math.floor((x + 1) / sx)));
      let r = 0,
        g = 0,
        b = 0,
        n = 0;
      for (let yy = y0; yy < y1 && yy < reg.height; yy++)
        for (let xx = x0; xx < x1 && xx < reg.width; xx++) {
          const i = (yy * reg.width + xx) * 4;
          r += reg.data[i]!;
          g += reg.data[i + 1]!;
          b += reg.data[i + 2]!;
          n++;
        }
      n = Math.max(1, n);
      px[y * w + x] =
        Math.abs(r / n - fill[0]) + Math.abs(g / n - fill[1]) + Math.abs(b / n - fill[2]) < 90 ? 1 : 0;
    }
  }
  const bx = (text.x - win.x) * sx;
  const by = (text.y - win.y) * sy;
  const seen = new Uint8Array(w * h);
  const stack: number[] = [];
  for (let y = Math.max(0, Math.floor(by)); y < Math.min(h, Math.floor(by + text.h * sy) + 1); y++)
    for (let x = Math.max(0, Math.floor(bx)); x < Math.min(w, Math.floor(bx + text.w * sx) + 1); x++)
      if (px[y * w + x]) {
        seen[y * w + x] = 1;
        stack.push(y * w + x);
      }
  if (!stack.length) return null;
  let minX = w,
    maxX = 0,
    minY = h,
    maxY = 0;
  const rowMin = new Int32Array(h).fill(w);
  const rowMax = new Int32Array(h).fill(-1);
  let i: number | undefined;
  while ((i = stack.pop()) !== undefined) {
    const x = i % w;
    const y = (i - x) / w;
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
    if (x < rowMin[y]!) rowMin[y] = x;
    if (x > rowMax[y]!) rowMax[y] = x;
    for (const [nx, ny] of [
      [x - 1, y],
      [x + 1, y],
      [x, y - 1],
      [x, y + 1],
    ] as const) {
      if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
      const j = ny * w + nx;
      if (!seen[j] && px[j]) {
        seen[j] = 1;
        stack.push(j);
      }
    }
  }
  // A balloon is closed.
  if (!(minX > 1 && minY > 1 && maxX < w - 2 && maxY < h - 2)) return null;
  const bw = maxX - minX + 1;
  const bh = maxY - minY + 1;
  let area = 0;
  for (let y = minY; y <= maxY; y++) if (rowMax[y]! >= rowMin[y]!) area += rowMax[y]! - rowMin[y]! + 1;
  const rect: Rect = { x: win.x + minX / sx, y: win.y + minY / sy, w: bw / sx, h: bh / sy };
  if (
    !(rect.w <= text.w * 3.2 + 40 && rect.h <= text.h * 4 + 40 && rect.w * rect.h <= text.w * text.h * 14) ||
    !holds(rect, text)
  )
    return null;
  // The balloon's real outline: each page row's span (rows hold the glyphs inside them, so the text is covered too;
  // the outline itself stays).
  const ir = integral(rect);
  const spans: ([number, number] | null)[] = [];
  for (let py = ir.y; py < ir.y + ir.h; py++) {
    const fy = Math.floor((py + 0.5 - win.y) * sy);
    if (fy < 0 || fy >= h || rowMax[fy]! < rowMin[fy]!) {
      spans.push(null);
      continue;
    }
    spans.push([win.x + (rowMin[fy]! + 0.5) / sx, win.x + (rowMax[fy]! + 0.5) / sx]);
  }
  return { rect, round: area / (bw * bh) < 0.9, spans, top: ir.y };
}

/** A transparent patch of `rect` with the balloon's own shape painted in `colour`. */
export function shapePatch(inside: Interior, colour: RGB, clip: Rect): Region {
  const r = integral(intersect(inset(inside.rect, 1, 1), clip));
  const data = new Uint8ClampedArray(Math.max(0, r.w * r.h) * 4);
  for (let y = 0; y < r.h; y++) {
    const span = inside.spans[r.y + y - inside.top];
    if (!span) continue;
    const from = Math.max(r.x, Math.ceil(span[0]));
    const to = Math.min(r.x + r.w, Math.floor(span[1]) + 1);
    for (let x = from; x < to; x++) {
      const i = (y * r.w + (x - r.x)) * 4;
      data[i] = colour[0];
      data[i + 1] = colour[1];
      data[i + 2] = colour[2];
      data[i + 3] = 255;
    }
  }
  return { x: r.x, y: r.y, width: r.w, height: r.h, data };
}

/** Whether the balloon's colour changes from its top to its bottom (a gradient box): probes 12% in from each end. */
export function isGradient(reg: Region, b: Rect): boolean {
  const probe = (y: number) => sampleFill(reg, { x: b.x + b.w / 2 - 6, y, w: 12, h: 4 });
  const top = probe(b.y + b.h * 0.12);
  const bottom = probe(b.y + b.h - b.h * 0.12 - 4);
  return dist(top, bottom) >= 40;
}

/** A copy of an area of a region, clipped to it; `null` when smaller than 2 pixels. */
export function crop(reg: Region, want: Rect): Region | null {
  const r = integral(intersect(want, bounds(reg)));
  if (r.w < 2 || r.h < 2) return null;
  const data = new Uint8ClampedArray(r.w * r.h * 4);
  for (let y = 0; y < r.h; y++) {
    const from = ((r.y + y - reg.y) * reg.width + (r.x - reg.x)) * 4;
    data.set(reg.data.subarray(from, from + r.w * 4), y * r.w * 4);
  }
  return { x: r.x, y: r.y, width: r.w, height: r.h, data };
}

/**
 * The pixels of the original letters inside `lines`: those clearly away from the colour around them. `around` is
 * sampled per line (from `src`), so a gradient behind the text is not mistaken for ink.
 */
export function inkMask(px: Region, lines: Rect[], src: Region): Uint8Array {
  const mask = new Uint8Array(px.width * px.height);
  for (const line of lines) {
    const bg = sampleFill(src, line);
    const box = inset({ x: line.x - px.x, y: line.y - px.y, w: line.w, h: line.h }, -2, -2);
    for (let y = Math.max(0, Math.floor(box.y)); y < Math.min(px.height, Math.ceil(box.y + box.h)); y++)
      for (let x = Math.max(0, Math.floor(box.x)); x < Math.min(px.width, Math.ceil(box.x + box.w)); x++) {
        const i = (y * px.width + x) * 4;
        if (dist([px.data[i]!, px.data[i + 1]!, px.data[i + 2]!], bg) > 110) mask[y * px.width + x] = 1;
      }
  }
  return mask;
}

/**
 * The letters' colour, and their outline when there is one: ink both clearly darker and clearly lighter than the
 * background, where the part that touches the background is the outline.
 */
export function inkLook(px: Region, mask: Uint8Array, background: RGB): Look | null {
  const bgLuma = luma(background);
  const colour = (i: number): RGB => [px.data[i * 4]!, px.data[i * 4 + 1]!, px.data[i * 4 + 2]!];
  const dark: number[] = [];
  const light: number[] = [];
  for (let i = 0; i < mask.length; i++) {
    if (!mask[i]) continue;
    const l = luma(colour(i));
    if (l < bgLuma - 0.25) dark.push(i);
    else if (l > bgLuma + 0.25) light.push(i);
  }
  const total = dark.length + light.length;
  if (total < 12) return null;
  const median = (idx: number[]): RGB => {
    const sorted = idx.map((i) => ({ i, l: luma(colour(i)) })).sort((a, b) => a.l - b.l);
    return colour(sorted[Math.floor(sorted.length / 2)]!.i);
  };
  const both = dark.length > total * 0.15 && light.length > total * 0.15;
  if (!both) return { text: median(dark.length >= light.length ? dark : light), stroke: null };
  const edgeShare = (idx: number[]) => {
    let edge = 0;
    for (const i of idx) {
      const x = i % px.width;
      const y = (i - x) / px.width;
      for (const [nx, ny] of [
        [x - 1, y],
        [x + 1, y],
        [x, y - 1],
        [x, y + 1],
      ] as const)
        if (nx >= 0 && nx < px.width && ny >= 0 && ny < px.height && !mask[ny * px.width + nx]) {
          edge++;
          break;
        }
    }
    return edge / Math.max(1, idx.length);
  };
  const [outline, fill] = edgeShare(dark) >= edgeShare(light) ? [dark, light] : [light, dark];
  // Outline area is about perimeter times width; the perimeter is the fill's own edge: its pixels with a 4-neighbour
  // that is not fill (fully outlined letters hardly touch the background at all).
  const member = new Uint8Array(mask.length);
  for (const i of fill) member[i] = 1;
  let perimeter = 0;
  for (const i of fill) {
    const x = i % px.width;
    const y = (i - x) / px.width;
    for (const [nx, ny] of [
      [x - 1, y],
      [x + 1, y],
      [x, y - 1],
      [x, y + 1],
    ] as const)
      if (nx >= 0 && nx < px.width && ny >= 0 && ny < px.height && !member[ny * px.width + nx]) {
        perimeter++;
        break;
      }
  }
  const width = Math.min(6, Math.max(1, outline.length / Math.max(1, perimeter)));
  return { text: median(fill), stroke: { color: median(outline), width } };
}

/**
 * Paints over the original letters with the picture around them: each covered pixel takes the colours found left,
 * right, above and below it (past the covered area), weighted by 1/steps², so gradients and soft shading carry on.
 */
export function repair(px: Region, mask: Uint8Array, grow: number): void {
  const { width: w, height: h } = px;
  let cover = mask;
  if (grow > 0) {
    cover = Uint8Array.from(mask);
    for (let y = 0; y < h; y++)
      for (let x = 0; x < w; x++) {
        if (!mask[y * w + x]) continue;
        for (let yy = Math.max(0, y - grow); yy <= Math.min(h - 1, y + grow); yy++)
          for (let xx = Math.max(0, x - grow); xx <= Math.min(w - 1, x + grow); xx++) cover[yy * w + xx] = 1;
      }
  }
  const source = Uint8ClampedArray.from(px.data);
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      if (!cover[y * w + x]) continue;
      let r = 0,
        g = 0,
        b = 0,
        weight = 0;
      for (const [dx, dy] of [
        [-1, 0],
        [1, 0],
        [0, -1],
        [0, 1],
      ] as const) {
        let xx = x,
          yy = y,
          steps = 0;
        while (xx >= 0 && xx < w && yy >= 0 && yy < h && cover[yy * w + xx]) {
          xx += dx;
          yy += dy;
          steps++;
        }
        if (xx < 0 || xx >= w || yy < 0 || yy >= h) continue;
        const j = (yy * w + xx) * 4;
        const k = 1 / (steps * steps);
        r += source[j]! * k;
        g += source[j + 1]! * k;
        b += source[j + 2]! * k;
        weight += k;
      }
      if (weight <= 0) continue;
      const i = (y * w + x) * 4;
      px.data[i] = Math.min(255, r / weight);
      px.data[i + 1] = Math.min(255, g / weight);
      px.data[i + 2] = Math.min(255, b / weight);
      px.data[i + 3] = 255;
    }
}

export type Plan =
  | { skip: true }
  | {
      skip: false;
      /** Pixels to lay over the page where the original letters are (a repaired picture or a balloon's own shape). */
      patch: Region | null;
      /** Where the translation goes. */
      box: Rect;
      look: Look | null;
      fill: RGB;
      /** A closed rectangular box: set in a book face. */
      narration: boolean;
      /** The original's line thickness. */
      thickness: number;
      closed: boolean;
      /** No closed balloon: lettered as one block in `box` (a caption box or the text's own area, items 19 to 21). */
      block: boolean;
      /** The letters were read on screentone (`look` is theirs): no flat balloon colour to judge the ink by. */
      tone: boolean;
      /** The colour laid over the original (a box fill or a patch): the letters' colours follow its brightness. */
      coverColor: RGB | null;
    };

export type PlanInput = {
  /** The original text's box. */
  text: Rect;
  /** The original lines' boxes (empty: the text box). */
  lines: Rect[];
  /** The page's median line thickness: much bigger text on art is a sound effect. 0 = unknown. */
  usualThickness: number;
  skipEffects: boolean;
  page: { width: number; height: number };
  /** The screentone caption box the text sits in (item 19), when there is one. */
  caption?: Rect | null;
  /** The other text on the page: left out when the tone around this text is read. */
  others?: Rect[];
  /** Whether the block fits `room` at its starting size (for free text's room); absent: always. */
  fits?: (room: Rect, lineHeight: number) => boolean;
};

/** Median of min(w, h) over line boxes. */
export const thicknessOf = (lines: Rect[]): number => {
  const t = lines.map((l) => Math.min(l.w, l.h)).sort((a, b) => a - b);
  return t.length ? t[Math.floor(t.length / 2)]! : 0;
};

/**
 * Where the lettering goes in a closed balloon: around the ORIGINAL text's centre (a joined balloon's middle is the
 * seam), about as big as the text's cover (at least 1.3 x its width, 1.4 x its height), clamped inside `inscribed`.
 */
export function placeAround(text: Rect, textCover: Rect, inscribed: Rect): Rect {
  const w = Math.min(inscribed.w, Math.max(textCover.w, text.w * 1.3));
  const h = Math.min(inscribed.h, Math.max(textCover.h, text.h * 1.4));
  const cx = text.x + text.w / 2;
  const cy = text.y + text.h / 2;
  const x = Math.min(Math.max(cx - w / 2, inscribed.x), inscribed.x + inscribed.w - w);
  const y = Math.min(Math.max(cy - h / 2, inscribed.y), inscribed.y + inscribed.h - h);
  return { x, y, w, h };
}

/** Whether a page point is inside the balloon's real shape. */
export const insideAt = (i: Interior, x: number, y: number) => {
  const span = i.spans[Math.floor(y) - i.top];
  return !!span && x >= span[0] && x <= span[1];
};

/** `placeAround`, then shrunk around its centre until its corners and side midpoints are inside the real outline. */
export function placeInside(text: Rect, textCover: Rect, room: Rect, inside: Interior): Rect {
  let p = placeAround(text, textCover, room);
  for (let n = 0; n < 14; n++) {
    const probes = [
      [p.x, p.y],
      [p.x + p.w, p.y],
      [p.x, p.y + p.h],
      [p.x + p.w, p.y + p.h],
      [p.x, p.y + p.h / 2],
      [p.x + p.w, p.y + p.h / 2],
    ] as const;
    if (probes.every(([x, y]) => insideAt(inside, x, y)) || p.w < text.w * 0.6) break;
    p = inset(p, p.w * 0.04, p.h * 0.02);
  }
  return p;
}

/** What to do to a balloon of a page; `win` is the area `windowFor(text, page)` of the page. */
export function planBalloon(win: Region, input: PlanInput): Plan {
  const { text, page } = input;
  const pageRect: Rect = { x: 0, y: 0, w: page.width, h: page.height };
  const lines = input.lines.length ? input.lines : [text];
  const thickness = thicknessOf(lines);
  const grow = Math.max(2, Math.round(thickness * 0.12));
  const fill = sampleFill(win, text);
  const pad = Math.max(4, Math.min(text.w, text.h) * 0.16);
  let cover = intersect(inset(text, -pad, -pad), pageRect);
  if (!(cover.w > 4 && cover.h > 4)) return { skip: true };

  const others = input.others ?? [];
  // A caption box counts only when it holds the whole text grown 0.3 L (item 22); it is the region: the white gaps
  // of the dots, or the letters' outline walls, are not a balloon.
  const caption =
    input.caption &&
    contains(
      inset(input.caption, -2, -2),
      intersect(inset(lines.reduce(union, text), -thickness * 0.3, -thickness * 0.3), pageRect),
    )
      ? input.caption
      : null;
  let inside = caption ? null : balloonInterior(win, text, fill);
  // A closed balloon is plain inside; a flood in screentone or shading is not one.
  if (
    inside &&
    !plainInside(win, text, thickness, [...others, ...lines], inside.rect, (x, y) => insideAt(inside!, x, y))
  )
    inside = null;
  if (!inside && input.skipEffects && input.usualThickness > 0 && thickness > input.usualThickness * 1.9)
    return { skip: true };

  const inkRect = lines.reduce(union, text);
  const px = crop(win, inset(inkRect, -(grow + 6), -(grow + 6)));
  const mask = px ? inkMask(px, lines, win) : null;
  // The balloon's own outline is not lettering: where the text touches it, keep it out of the ink.
  if (px && mask && inside) {
    const room = inset(inside.rect, 1, 1);
    for (let y = 0; y < px.height; y++)
      for (let x = 0; x < px.width; x++) {
        const gx = px.x + x + 0.5;
        const gy = px.y + y + 0.5;
        if (gx < room.x || gx > room.x + room.w || gy < room.y || gy > room.y + room.h)
          mask[y * px.width + x] = 0;
      }
  }
  const look = px && mask ? inkLook(px, mask, fill) : null;

  let patch: Region | null;
  let block = false;
  let tone = false;
  let coverColor: RGB | null = null;
  let boxed = false;
  let lookOut = look;
  if (inside && !isGradient(win, inside.rect)) {
    // The whole inside of the balloon is cleared; the lettering uses the box inscribed in it.
    patch = shapePatch(inside, fill, bounds(win));
    const r = inset(inside.rect, 1, 1);
    const k = inside.round ? 0.15 : 0.04;
    cover = placeInside(text, cover, inset(r, r.w * k, r.h * k), inside);
  } else if (!inside) {
    // No closed balloon (items 19 to 22): one block in its room, started at the original line height.
    block = true;
    const covered = caption ? toneCover(win, lines, caption, thickness, grow, others) : null;
    if (caption && covered) {
      // A caption box: the tone laid flat over it.
      patch = covered.patch;
      lookOut = covered.look;
      tone = true;
      coverColor = covered.background;
      boxed = true;
      cover = intersect(letteringRoom(inkRect, caption, thickness), pageRect);
    } else {
      const flat = smooth(win, inkRect, thickness, others) ? null : flatPatch(win, lines, thickness, others);
      if (flat) {
        // Tone, hatching or art and no box: one flat rounded patch, lettered inside it.
        patch = roundedPatch(flat.rect, flat.color, thickness * 0.2);
        coverColor = flat.color;
        tone = true;
        lookOut = null;
        cover = inset(flat.rect, thickness * 0.15, thickness * 0.15);
      } else if (px && mask) {
        // Paper or a soft gradient: the letters are repaired from the picture around them.
        repair(px, mask, grow);
        patch = px;
        const fits = input.fits;
        cover = intersect(
          freeRoom(win, inkRect, thickness, (r) => (fits ? fits(r, thickness) : true)),
          pageRect,
        );
      } else {
        patch = null;
        cover = intersect(inset(inkRect, -inkRect.w * 0.075, -inkRect.h * 0.075), pageRect);
      }
    }
  } else if (px && mask) {
    // A gradient box or shading around the text: only the letters are painted out, with the picture around them, so
    // the art stays and gradients carry on underneath.
    repair(px, mask, grow);
    patch = px;
    cover = placeAround(text, cover, inset(inside!.rect, inside!.rect.w * 0.06, inside!.rect.h * 0.1));
  } else {
    patch = shapePatch(
      {
        rect: cover,
        round: true,
        spans: Array.from(
          { length: Math.ceil(cover.h) + 1 },
          () => [cover.x, cover.x + cover.w] as [number, number],
        ),
        top: Math.floor(cover.y),
      },
      fill,
      bounds(win),
    );
  }
  return {
    skip: false,
    patch,
    box: cover,
    look: lookOut,
    fill,
    narration: inside ? !inside.round : boxed,
    thickness,
    closed: !!inside,
    block,
    tone,
    coverColor,
  };
}

export type Ink = {
  color: RGB;
  /** Outline colour and width as a share of the font size, or null. */
  stroke: { color: RGB; em: number } | null;
};

/** The colour to letter in: the original's own when it reads on the balloon, and its outline; else black or white. */
export function chooseInk(look: Look | null, fill: RGB, thickness: number): Ink {
  let color: RGB = luma(fill) > 0.45 ? [0, 0, 0] : [255, 255, 255];
  let stroke: Ink['stroke'] = null;
  if (look) {
    if (look.stroke) {
      color = look.text;
      const percent = Math.min(14, Math.max(3, (look.stroke.width / Math.max(1, thickness)) * 220));
      stroke = { color: look.stroke.color, em: percent / 100 };
    } else if (Math.abs(luma(look.text) - luma(fill)) > 0.35) color = look.text;
  }
  return { color, stroke };
}

/** Whether lines on a page need a sound effect pass: the font is never larger than 1.1 x the original's thickness. */
/**
 * The colour and outline of a block lettered with no closed balloon (items 20, 21): the original letters' own, and
 * their outline in page pixels (capped at 0.2 line heights, drawn outside the letters). `fill` is the free text's
 * background: letters that would not read on it keep black or white; on screentone (`fill` null) the letters' colour
 * is always taken, black when none was found.
 */
export function chooseBlockInk(
  look: Look | null,
  fill: RGB | null,
  lineHeight: number,
): { color: RGB; stroke: { color: RGB; px: number } | null } {
  let color: RGB = fill ? (luma(fill) > 0.45 ? [0, 0, 0] : [255, 255, 255]) : [0, 0, 0];
  let stroke: { color: RGB; px: number } | null = null;
  if (look) {
    if (look.stroke) {
      color = look.text;
      stroke = {
        color: look.stroke.color,
        px: Math.min(Math.max(1, lineHeight * 0.2), Math.max(1, look.stroke.width)),
      };
    } else if (!fill || Math.abs(luma(look.text) - luma(fill)) > 0.35) color = look.text;
  }
  return { color, stroke };
}

/** Colours on a cover (box fill or patch, item 22): dark letters in a white outline on light or mid grey, else the reverse. */
export function coverInk(cover: RGB, lineHeight: number): { color: RGB; stroke: { color: RGB; px: number } } {
  const light = luma(cover) >= 0.35;
  return {
    color: light ? [0, 0, 0] : [255, 255, 255],
    stroke: { color: light ? [255, 255, 255] : [0, 0, 0], px: Math.min(4, Math.max(1.5, lineHeight * 0.1)) },
  };
}

export const sizeCap = (thickness: number) => (thickness > 0 ? thickness * 1.1 : Infinity);
