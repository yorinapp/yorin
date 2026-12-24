/**
 * Text on screentone (halftone dots, as in most scanned manga narration): finds the caption box around it, reads the
 * letters' colours without the dots, and covers them with the tone's own flat colour instead of smearing the dots into
 * streaks. A port of the iOS `MangaTone` (`MangaInk.swift`, lettering items 19 and 20). Pure functions on RGBA regions;
 * all rectangles are page pixels, and a region passed in must cover what the function reads (it clips to the region).
 */
import {
  crop,
  inkLook,
  inset,
  intersect,
  luma,
  sampleFill,
  union,
  type Look,
  type Rect,
  type Region,
  type RGB,
} from './ink';

/** A colour, 0..1 per channel. */
type Rgb1 = [number, number, number];
const luma1 = ([r, g, b]: Rgb1) => 0.299 * r + 0.587 * g + 0.114 * b;

/** Luma per pixel (0..1) and a box blur of radius `r` (luma and colour), from integral images. */
class Field {
  readonly w: number;
  readonly h: number;
  readonly r: number;
  readonly raw: Float32Array;
  readonly blur: Float32Array;
  readonly #sums: Float64Array[];

  constructor(px: Region, radius: number) {
    this.w = px.width;
    this.h = px.height;
    this.r = radius;
    const { w, h } = this;
    this.raw = new Float32Array(w * h);
    const iw = w + 1;
    this.#sums = [0, 1, 2].map(() => new Float64Array(iw * (h + 1)));
    for (let c = 0; c < 3; c++) {
      const s = this.#sums[c]!;
      for (let y = 0; y < h; y++) {
        let row = 0;
        for (let x = 0; x < w; x++) {
          row += px.data[(y * w + x) * 4 + c]!;
          s[(y + 1) * iw + x + 1] = s[y * iw + x + 1]! + row;
        }
      }
    }
    for (let i = 0; i < w * h; i++)
      this.raw[i] =
        (0.299 * px.data[i * 4]! + 0.587 * px.data[i * 4 + 1]! + 0.114 * px.data[i * 4 + 2]!) / 255;
    this.blur = new Float32Array(w * h);
    for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) this.blur[y * w + x] = luma1(this.color(x, y));
  }

  /** Blurred colour at (x, y), 0..1 per channel. */
  color(x: number, y: number): Rgb1 {
    const { w, h, r } = this;
    const x0 = Math.max(0, x - r);
    const y0 = Math.max(0, y - r);
    const x1 = Math.min(w, x + r + 1);
    const y1 = Math.min(h, y + r + 1);
    const iw = w + 1;
    const n = Math.max(1, (x1 - x0) * (y1 - y0)) * 255;
    const at = (c: number) => {
      const s = this.#sums[c]!;
      return (s[y1 * iw + x1]! - s[y0 * iw + x1]! - s[y1 * iw + x0]! + s[y0 * iw + x0]!) / n;
    };
    return [at(0), at(1), at(2)];
  }
}

/** The blur radius: about the dot spacing of usual screentones at this text size. */
export const toneRadius = (lineHeight: number) => Math.max(2, Math.min(6, Math.round(lineHeight * 0.12)));

/** Halftone: pixels differ from their blurred surroundings by 0.06 or more on average (flat colour, gradients and paper are below 0.03). */
export const TEXTURE_THRESHOLD = 0.06;

const median = (v: number[]) => {
  if (!v.length) return 0;
  const s = [...v].sort((a, b) => a - b);
  return s[Math.floor(s.length / 2)]!;
};

/** A mask (w x h, origin at `window`) of `rects` grown by `grow`. */
function maskOf(rects: Rect[], grow: number, window: Rect, w: number, h: number): Uint8Array {
  const m = new Uint8Array(w * h);
  for (const rect of rects) {
    const bx = rect.x - grow - window.x;
    const by = rect.y - grow - window.y;
    const y0 = Math.max(0, Math.trunc(by));
    const y1 = Math.min(h, Math.ceil(by + rect.h + 2 * grow));
    const x0 = Math.max(0, Math.trunc(bx));
    const x1 = Math.min(w, Math.ceil(bx + rect.w + 2 * grow));
    for (let y = y0; y < y1; y++) for (let x = x0; x < x1; x++) m[y * w + x] = 1;
  }
  return m;
}

const bounds = (r: Region): Rect => ({ x: r.x, y: r.y, w: r.width, h: r.height });

/** Whether the text's surroundings (a ring one line height wide, other text left out) are screentone. */
export function textured(reg: Region, text: Rect, lineHeight: number, obstacles: Rect[]): boolean {
  const px = crop(reg, inset(text, -lineHeight, -lineHeight));
  if (!px) return false;
  const field = new Field(px, toneRadius(lineHeight));
  const skip = maskOf([...obstacles, text], lineHeight * 0.2, bounds(px), px.width, px.height);
  let total = 0;
  let n = 0;
  for (let i = 0; i < px.width * px.height; i++) {
    if (skip[i]) continue;
    total += Math.abs(field.raw[i]! - field.blur[i]!);
    n++;
  }
  return n >= 40 && total / n >= TEXTURE_THRESHOLD;
}

/**
 * The median |pixel luma - blurred luma| in a ring `ringWidth` wide (default one line height) around the text, other
 * text grown 0.2 L left out; with `within` and `shape` only pixels well inside the shape (the blur never touches its
 * outline). High only when most pixels are dots, not for a few letters' edges. `null`: fewer than 40 pixels.
 */
export function typicalTexture(
  reg: Region,
  text: Rect,
  lineHeight: number,
  obstacles: Rect[],
  opts: { within?: Rect; shape?: (x: number, y: number) => boolean; ringWidth?: number } = {},
): number | null {
  const ringW = opts.ringWidth ?? lineHeight;
  let window = inset(text, -ringW, -ringW);
  if (opts.within) window = intersect(window, opts.within);
  if (window.w <= 0 || window.h <= 0) return null;
  const px = crop(reg, window);
  if (!px) return null;
  const field = new Field(px, toneRadius(lineHeight));
  const skip = maskOf([...obstacles, text], lineHeight * 0.2, bounds(px), px.width, px.height);
  const r = field.r + 1;
  const dev: number[] = [];
  for (let i = 0; i < px.width * px.height; i++) {
    if (skip[i]) continue;
    if (opts.shape) {
      const x = px.x + (i % px.width) + 0.5;
      const y = px.y + Math.floor(i / px.width) + 0.5;
      const f = opts.shape;
      if (!(f(x, y) && f(x - r, y) && f(x + r, y) && f(x, y - r) && f(x, y + r))) continue;
    }
    dev.push(Math.abs(field.raw[i]! - field.blur[i]!));
  }
  return dev.length >= 40 ? median(dev) : null;
}

/**
 * A closed balloon is plain inside (median texture under 0.01 in a ring of min(L, 16 px) around the text, inside it
 * and away from its outline); a "balloon" flooded in screentone or shading is not one (item 22).
 */
export function plainInside(
  reg: Region,
  text: Rect,
  lineHeight: number,
  obstacles: Rect[],
  balloon: Rect,
  shape: (x: number, y: number) => boolean,
): boolean {
  const t = typicalTexture(reg, text, lineHeight, obstacles, {
    within: balloon,
    shape,
    ringWidth: Math.min(lineHeight, 16),
  });
  if (t === null) {
    // Fewer than 40 measurable pixels counts as plain, except a flood that lies within the text box grown 0.25 L:
    // outlined letters on tone wall in their own box, which is no balloon (item 22b).
    // (this flood's rect includes its outline, about 3 px a side, so that much slack.)
    const g = inset(text, -lineHeight * 0.25 - 3, -lineHeight * 0.25 - 3);
    const within =
      balloon.x >= g.x &&
      balloon.y >= g.y &&
      balloon.x + balloon.w <= g.x + g.w &&
      balloon.y + balloon.h <= g.y + g.h;
    return !within;
  }
  return t < 0.01;
}

/** Smooth surroundings (paper, flat colour, soft gradients): median texture in a ring one line height wide under 0.01. */
export function smooth(reg: Region, text: Rect, lineHeight: number, obstacles: Rect[]): boolean {
  return (typicalTexture(reg, text, lineHeight, obstacles) ?? 0) < 0.01;
}

/**
 * The flat patch over text on tone or art when no caption box was found (item 22): the block's box grown 0.3 L, then
 * grown to hold every dark (luma < 0.35) or light (> 0.85) blob touching its edge band that is letter-sized (at most
 * 1.2 L each way), at most one L further per side. Its colour is the median blurred colour of a 0.3 L ring around it.
 */
export function flatPatch(
  reg: Region,
  lines: Rect[],
  lineHeight: number,
  obstacles: Rect[],
): { rect: Rect; color: RGB } | null {
  if (!lines.length) return null;
  const pageRect = bounds(reg);
  let rect = intersect(inset(lines.reduce(union), -lineHeight * 0.3, -lineHeight * 0.3), pageRect);
  const limit = intersect(inset(rect, -lineHeight, -lineHeight), pageRect);
  const px = crop(reg, inset(limit, -lineHeight, -lineHeight));
  if (!px) return null;
  const { width: w, height: h } = px;
  const field = new Field(px, toneRadius(lineHeight));
  const rel = (r: Rect): Rect => ({ x: r.x - px.x, y: r.y - px.y, w: r.w, h: r.h });
  const local = rel(rect);
  const bound = rel(limit);
  const seen = new Uint8Array(w * h);
  let gx0 = local.x,
    gy0 = local.y,
    gx1 = local.x + local.w,
    gy1 = local.y + local.h;
  const biggest = Math.trunc(lineHeight * 1.2);
  const ink = (i: number) => (field.raw[i]! < 0.35 ? 1 : field.raw[i]! > 0.85 ? 2 : 0);
  const y0 = Math.max(0, Math.trunc(local.y));
  const y1 = Math.min(h - 1, Math.trunc(local.y + local.h));
  const x0 = Math.max(0, Math.trunc(local.x));
  const x1 = Math.min(w - 1, Math.trunc(local.x + local.w));
  if (y0 < y1 && x0 < x1)
    for (let y = y0; y <= y1; y++)
      for (let x = x0; x <= x1; x++) {
        if (!(y < y0 + 2 || y > y1 - 2 || x < x0 + 2 || x > x1 - 2)) continue;
        const start = y * w + x;
        const kind = ink(start);
        if (!kind || seen[start]) continue;
        const stack = [start];
        let minX = x,
          maxX = x,
          minY = y,
          maxY = y,
          big = false;
        seen[start] = 1;
        while (stack.length && !big) {
          const i = stack.pop()!;
          const cx = i % w;
          const cy = (i - cx) / w;
          minX = Math.min(minX, cx);
          maxX = Math.max(maxX, cx);
          minY = Math.min(minY, cy);
          maxY = Math.max(maxY, cy);
          if (maxX - minX > biggest || maxY - minY > biggest) big = true;
          for (const [nx, ny] of [
            [cx - 1, cy],
            [cx + 1, cy],
            [cx, cy - 1],
            [cx, cy + 1],
          ] as const) {
            if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
            const j = ny * w + nx;
            if (!seen[j] && ink(j) === kind) {
              seen[j] = 1;
              stack.push(j);
            }
          }
        }
        if (!big) {
          gx0 = Math.min(gx0, minX);
          gy0 = Math.min(gy0, minY);
          gx1 = Math.max(gx1, maxX + 1);
          gy1 = Math.max(gy1, maxY + 1);
        }
      }
  const grown = intersect({ x: gx0, y: gy0, w: gx1 - gx0, h: gy1 - gy0 }, bound);
  rect = { x: grown.x + px.x, y: grown.y + px.y, w: grown.w, h: grown.h };
  // The colour around it.
  const ring = rel(inset(rect, -lineHeight * 0.3, -lineHeight * 0.3));
  const inner = rel(rect);
  const skip = maskOf(obstacles, lineHeight * 0.2, bounds(px), w, h);
  const samples: Rgb1[] = [];
  for (let y = Math.max(0, Math.trunc(ring.y)); y < Math.min(h, Math.trunc(ring.y + ring.h)); y++)
    for (let x = Math.max(0, Math.trunc(ring.x)); x < Math.min(w, Math.trunc(ring.x + ring.w)); x++) {
      const cx = x + 0.5;
      const cy = y + 0.5;
      const inside = cx >= inner.x && cx <= inner.x + inner.w && cy >= inner.y && cy <= inner.y + inner.h;
      if (!inside && !skip[y * w + x]) samples.push(field.color(x, y));
    }
  if (!samples.length) return null;
  samples.sort((a, b) => luma1(a) - luma1(b));
  const m = samples[Math.floor(samples.length / 2)]!;
  return { rect, color: [m[0] * 255, m[1] * 255, m[2] * 255] };
}

/** A solid rounded rectangle as an image (corner radius `radius`), to lay over the page. */
export function roundedPatch(rect: Rect, color: RGB, radius: number): Region {
  const x = Math.floor(rect.x);
  const y = Math.floor(rect.y);
  const width = Math.max(1, Math.ceil(rect.x + rect.w) - x);
  const height = Math.max(1, Math.ceil(rect.y + rect.h) - y);
  const data = new Uint8ClampedArray(width * height * 4);
  const r = Math.min(radius, rect.w / 2, rect.h / 2);
  for (let j = 0; j < height; j++)
    for (let i = 0; i < width; i++) {
      const px = x + i + 0.5;
      const py = y + j + 0.5;
      if (px < rect.x || px > rect.x + rect.w || py < rect.y || py > rect.y + rect.h) continue;
      const cx = Math.min(Math.max(px, rect.x + r), rect.x + rect.w - r);
      const cy = Math.min(Math.max(py, rect.y + r), rect.y + rect.h - r);
      if ((px - cx) ** 2 + (py - cy) ** 2 > r * r) continue;
      data.set([color[0], color[1], color[2], 255], (j * width + i) * 4);
    }
  return { x, y, width, height, data };
}

/**
 * Room for free text on smooth paper (item 22): from the text's box grown 15%, widen (4% of the width per side and
 * step, up to twice the width) and then heighten (0.25 L per side and step, up to 2 L more) while the added strips
 * hold no ink (every pixel within 0.2 luma of the paper) and the text does not yet fit at its original size.
 */
export function freeRoom(reg: Region, text: Rect, lineHeight: number, fits: (room: Rect) => boolean): Rect {
  const pageRect = bounds(reg);
  let room = intersect(inset(text, -text.w * 0.075, -text.h * 0.075), pageRect);
  if (fits(room)) return room;
  const px = crop(reg, intersect(inset(text, -text.w * 0.6, -lineHeight * 1.2), pageRect));
  if (!px) return room;
  const paper = luma(sampleFill(reg, text));
  const clear = (r: Rect) => {
    const x0 = r.x - px.x;
    const y0 = r.y - px.y;
    if (x0 < 0 || y0 < 0 || x0 + r.w > px.width || y0 + r.h > px.height) return false;
    for (let y = Math.trunc(y0); y < Math.trunc(y0 + r.h); y++)
      for (let x = Math.trunc(x0); x < Math.trunc(x0 + r.w); x++) {
        const i = (y * px.width + x) * 4;
        const l = (0.299 * px.data[i]! + 0.587 * px.data[i + 1]! + 0.114 * px.data[i + 2]!) / 255;
        if (Math.abs(l - paper) > 0.2) return false;
      }
    return true;
  };
  while (room.w < text.w * 2 && !fits(room)) {
    const d = text.w * 0.04;
    if (
      !clear({ x: room.x - d, y: room.y, w: d, h: room.h }) ||
      !clear({ x: room.x + room.w, y: room.y, w: d, h: room.h })
    )
      break;
    room = inset(room, -d, 0);
  }
  while (room.h < text.h + lineHeight * 2 && !fits(room)) {
    const d = lineHeight * 0.25;
    if (
      !clear({ x: room.x, y: room.y - d, w: room.w, h: d }) ||
      !clear({ x: room.x, y: room.y + room.h, w: room.w, h: d })
    )
      break;
    room = inset(room, 0, -d);
  }
  return room;
}

/**
 * The straight-edged tone box around text on screentone (lettering item 19), in page pixels: each side moves out a
 * pixel at a time (left and right first, then top and bottom) while at least half of the new row or column (other text
 * left out) stays within 0.12 of the tone (followed slowly, 20% per step, so gradients are fine but the blurred ramp of
 * an edge is not). A side with no edge within 8 line heights of tone stops half a line height past the text; with
 * fewer than 3 real edges there is no box. `reg` should cover the text grown by `max(10 L, 200)`.
 */
export function captionBox(reg: Region, text: Rect, lineHeight: number, obstacles: Rect[]): Rect | null {
  if (lineHeight < 4 || !textured(reg, text, lineHeight, obstacles)) return null;
  const reach = Math.max(lineHeight * 10, 200);
  const px = crop(reg, inset(text, -reach, -reach));
  if (!px) return null;
  const field = new Field(px, toneRadius(lineHeight));
  const { width: w, height: h } = px;
  const skip = maskOf([...obstacles, text], lineHeight * 0.4, bounds(px), w, h);
  const start = inset(
    { x: text.x - px.x, y: text.y - px.y, w: text.w, h: text.h },
    -lineHeight * 0.3,
    -lineHeight * 0.3,
  );
  // Inclusive bounds so far: top, bottom, left, right.
  const side = [
    Math.max(0, Math.trunc(start.y)),
    Math.min(h - 1, Math.trunc(start.y + start.h)),
    Math.max(0, Math.trunc(start.x)),
    Math.min(w - 1, Math.trunc(start.x + start.w)),
  ];
  const initial = [...side];
  const limit = Math.trunc(lineHeight * 8);
  const limitOf = (k: number) => (k < 2 ? h : w);
  const sign = (k: number) => (k === 0 || k === 2 ? -1 : 1);
  // Top, bottom, left, right: the line just outside, with how many pixels it has and the tone of those that count.
  const values = (k: number, c: number): { all: number; tone: number[] } => {
    const tone: number[] = [];
    if (k < 2) {
      // Rows: only the outer fifth on each side, beside the text, so letters the OCR missed in the middle of the box
      // do not end it.
      const band = Math.max(4, Math.trunc((side[3]! - side[2]! + 1) / 5));
      let all = 0;
      for (let x = side[2]!; x <= side[3]!; x++) {
        if (!(x < side[2]! + band || x > side[3]! - band)) continue;
        all++;
        if (!skip[c * w + x]) tone.push(field.blur[c * w + x]!);
      }
      return { all, tone };
    }
    for (let y = side[0]!; y <= side[1]!; y++) if (!skip[y * w + c]) tone.push(field.blur[y * w + c]!);
    return { all: side[1]! - side[0]! + 1, tone };
  };
  // The tone next to the text (a half line height ring) is where every side starts from.
  const ring: number[] = [];
  const around = inset(start, -lineHeight * 0.5, -lineHeight * 0.5);
  for (let y = Math.max(0, Math.trunc(around.y)); y < Math.min(h, Math.trunc(around.y + around.h)); y++)
    for (let x = Math.max(0, Math.trunc(around.x)); x < Math.min(w, Math.trunc(around.x + around.w)); x++)
      if (!skip[y * w + x]) ring.push(field.blur[y * w + x]!);
  if (ring.length < 20) return null;
  const ref = [0, 0, 0, 0].map(() => median(ring));
  const done = [false, false, false, false];
  const edge = [false, false, false, false];
  const travelled = [0, 0, 0, 0];
  // Left and right first (beside the text there is only tone), then top and bottom across the whole width, where text
  // the OCR missed is a small part of each row.
  for (const k of [2, 3, 0, 1]) {
    const passes = (tone: number[]) =>
      tone.filter((t) => Math.abs(t - ref[k]!) <= 0.12).length >= 0.5 * tone.length;
    while (!done[k]) {
      const next = side[k]! + sign(k);
      if (next < 0 || next >= limitOf(k)) {
        done[k] = true;
        continue;
      }
      const { all, tone } = values(k, next);
      if (tone.length < 0.3 * all) {
        side[k] = next;
        continue;
      }
      // Letters (and their outline) poking out of the OCR boxes fail a few rows: the box goes on when tone comes back
      // within 0.6 line heights.
      if (!passes(tone)) {
        let back = 0;
        for (let d = 1; d <= Math.max(1, Math.trunc(lineHeight * 0.6)); d++) {
          const c = next + sign(k) * d;
          if (c < 0 || c >= limitOf(k)) continue;
          const v = values(k, c);
          if (v.tone.length >= 0.3 * v.all && passes(v.tone)) {
            back = d;
            break;
          }
        }
        if (back) {
          side[k] = next + sign(k) * back;
          continue;
        }
      }
      if (passes(tone)) {
        side[k] = next;
        // Followed slowly: a gradient moves it, the blurred ramp of an edge does not.
        ref[k] = 0.8 * ref[k]! + 0.2 * median(tone);
        travelled[k]!++;
        if (travelled[k]! > limit) done[k] = true;
      } else {
        done[k] = true;
        edge[k] = true;
      }
    }
    if (!edge[k]) {
      const half = Math.trunc(lineHeight * 0.5);
      side[k] = Math.min(Math.max(0, initial[k]! + sign(k) * half), limitOf(k) - 1);
    }
  }
  // Only a box with all four edges found counts (a box guessed on fewer sides let old letters show).
  if (edge.includes(false)) return null;
  return {
    x: px.x + side[2]!,
    y: px.y + side[0]!,
    w: side[3]! - side[2]! + 1,
    h: side[1]! - side[0]! + 1,
  };
}

export type ToneCover = {
  /** The tone laid over the letters: transparent where nothing changes, `rect` is where it goes. */
  patch: Region;
  /** The original letters' colour and outline, read without the dots. */
  look: Look | null;
  /** The tone laid down at the middle of the text. */
  background: RGB;
};

export function dilate(m: Uint8Array, w: number, h: number, by: number): Uint8Array {
  if (by <= 0) return m;
  const out = Uint8Array.from(m);
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      if (!m[y * w + x]) continue;
      for (let yy = Math.max(0, y - by); yy <= Math.min(h - 1, y + by); yy++)
        for (let xx = Math.max(0, x - by); xx <= Math.min(w - 1, x + by); xx++) out[yy * w + xx] = 1;
    }
  return out;
}

/** 3 x 3 opening: erode, then dilate; removes dots and specks narrower than 3 px. */
export function open(m: Uint8Array, w: number, h: number): Uint8Array {
  const eroded = new Uint8Array(w * h);
  for (let y = 1; y < h - 1; y++)
    for (let x = 1; x < w - 1; x++) {
      if (!m[y * w + x]) continue;
      let all = true;
      for (let dy = -1; dy <= 1 && all; dy++)
        for (let dx = -1; dx <= 1; dx++)
          if (!m[(y + dy) * w + x + dx]) {
            all = false;
            break;
          }
      if (all) eroded[y * w + x] = 1;
    }
  return dilate(eroded, w, h, 1);
}

/**
 * Covers text on screentone (lettering item 20): the tone colour of each row (median of the blurred tone around the
 * text in that row, smoothed over half a line height up and down) is laid flat, with a 2 px soft edge, over the whole
 * caption box (text the OCR missed in it too), or with no box over the letters' own pixels grown by `grow`.
 * The letters are the pixels well darker (0.3) or lighter (0.2) than the tone, with lone dots removed (3 x 3
 * opening). `null` when the background is not screentone and there is no box.
 */
export function cover(
  reg: Region,
  lines: Rect[],
  caption: Rect | null,
  lineHeight: number,
  grow: number,
  obstacles: Rect[],
): ToneCover | null {
  if (!lines.length) return null;
  const text = lines.reduce(union);
  if (!caption && !textured(reg, text, lineHeight, obstacles)) return null;
  const px = crop(reg, inset(caption ? union(caption, text) : text, -lineHeight, -lineHeight));
  if (!px) return null;
  const { width: w, height: h } = px;
  const win = bounds(px);
  const field = new Field(px, toneRadius(lineHeight));
  const halo = maskOf(lines, lineHeight * 0.2, win, w, h);
  const others = maskOf(obstacles, lineHeight * 0.2, win, w, h);
  const inBox = caption ? maskOf([inset(caption, 2, 2)], 0, win, w, h) : null;
  // Tone per row.
  const rows: (Rgb1 | null)[] = new Array(h).fill(null);
  for (let y = 0; y < h; y++) {
    const samples: Rgb1[] = [];
    for (let x = 0; x < w; x++) {
      const i = y * w + x;
      if (halo[i] || others[i] || (inBox && !inBox[i])) continue;
      samples.push(field.color(x, y));
    }
    if (samples.length >= 4) {
      samples.sort((a, b) => luma1(a) - luma1(b));
      rows[y] = samples[Math.floor(samples.length / 2)]!;
    }
  }
  const any = rows.findIndex((r) => r);
  if (any < 0) return null;
  const filled = rows.map((r) => r ?? rows[any]!);
  let last = rows[any]!;
  for (let y = 0; y < h; y++) {
    if (rows[y]) last = rows[y]!;
    else filled[y] = last;
  }
  const span = Math.max(2 * field.r, Math.trunc(lineHeight / 2));
  const tone: Rgb1[] = Array.from({ length: h }, (_, y) => {
    const lo = Math.max(0, y - span);
    const hi = Math.min(h - 1, y + span);
    const sum: Rgb1 = [0, 0, 0];
    for (let k = lo; k <= hi; k++) for (let c = 0; c < 3; c++) sum[c]! += filled[k]![c]!;
    return [sum[0]! / (hi - lo + 1), sum[1]! / (hi - lo + 1), sum[2]! / (hi - lo + 1)];
  });
  // The letters: clearly darker or lighter than the tone, without lone dots.
  const core = maskOf(lines, 2, win, w, h);
  const dark = new Uint8Array(w * h);
  const light = new Uint8Array(w * h);
  for (let i = 0; i < w * h; i++) {
    if (!halo[i]) continue;
    const t = luma1(tone[Math.floor(i / w)]!);
    if (core[i] && field.raw[i]! < t - 0.3) dark[i] = 1;
    if (field.raw[i]! > t + 0.2) light[i] = 1;
  }
  const od = open(dark, w, h);
  const ol = open(light, w, h);
  const glyphs = new Uint8Array(w * h);
  for (let i = 0; i < w * h; i++) glyphs[i] = od[i] || ol[i] ? 1 : 0;
  const m = tone[Math.floor(h / 2)]!;
  const background: RGB = [m[0] * 255, m[1] * 255, m[2] * 255];
  const look = inkLook(px, glyphs, background);
  // What is covered: the text area in the box, or the letters grown a little, with a soft edge: full inside, two
  // thirds and one third in the two pixel rings outside.
  const area = inBox ?? dilate(glyphs, w, h, grow);
  const alpha = new Float32Array(w * h);
  for (let i = 0; i < w * h; i++) alpha[i] = area[i] ? 1 : 0;
  let reached = area;
  for (let step = 1; step <= 2; step++) {
    const next = dilate(reached, w, h, 1);
    for (let i = 0; i < w * h; i++) if (next[i] && !reached[i]) alpha[i] = 1 - step / 3;
    reached = next;
  }
  // Only the covered part is kept, as an image of its own: what is not covered stays the page, and neighbouring
  // patches never lay old letters back over each other.
  let x0 = w,
    y0 = h,
    x1 = -1,
    y1 = -1;
  for (let i = 0; i < w * h; i++)
    if (alpha[i]! > 0) {
      const x = i % w;
      const y = (i - x) / w;
      x0 = Math.min(x0, x);
      x1 = Math.max(x1, x);
      y0 = Math.min(y0, y);
      y1 = Math.max(y1, y);
    }
  if (x1 < 0) return null;
  const pw = x1 - x0 + 1;
  const ph = y1 - y0 + 1;
  const data = new Uint8ClampedArray(pw * ph * 4);
  for (let y = 0; y < ph; y++)
    for (let x = 0; x < pw; x++) {
      const i = (y0 + y) * w + x0 + x;
      const a = alpha[i]!;
      if (a <= 0) continue;
      const t = tone[Math.floor(i / w)]!;
      data.set([t[0] * 255, t[1] * 255, t[2] * 255, a * 255], (y * pw + x) * 4);
    }
  return { patch: { x: px.x + x0, y: px.y + y0, width: pw, height: ph, data }, look, background };
}
