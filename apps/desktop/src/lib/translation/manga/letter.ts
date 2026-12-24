import type { MangaBalloon, MangaLine } from '../types';
import { groupByBalloon, lineBalloon } from './groups';
import { captionBox, textured } from './tone';
import {
  chooseBlockInk,
  coverInk,
  chooseInk,
  crop,
  intersect,
  planBalloon,
  sizeCap,
  thicknessOf,
  union,
  windowFor,
  inset,
  type Rect,
  type Region,
  type RGB,
} from './ink';

/** How one balloon is lettered over the page; everything in fractions of the page unless noted. */
export type Lettering = {
  /** A sound effect: the original stays as drawn. */
  skip: boolean;
  /** Object URL of the pixels laid over the original letters (repaired picture or the balloon's own shape). */
  patchUrl: string | null;
  patch: Rect;
  box: Rect;
  color: string;
  /** Black or white by the balloon's brightness (the "Black and white" colours). */
  plain: string;
  stroke: { color: string; em: number } | null;
  narration: boolean;
  /** The original's line thickness and the largest the font may be, in page pixels (0: unknown). */
  thickness: number;
  maxFont: number;
  /** No closed balloon: one block lettered in `box` from the original line height, shrunk to fit (items 19 to 21). */
  block: boolean;
  /** A block's outline width in page pixels, drawn outside the letters. */
  strokePx: number;
};

const css = ([r, g, b]: RGB) => `rgb(${r} ${g} ${b})`;
const frac = (r: Rect, w: number, h: number): Rect => ({ x: r.x / w, y: r.y / h, w: r.w / w, h: r.h / h });

/**
 * Reads each balloon's neighbourhood from the decoded page and works out how to letter it (see `ink.ts`). The page is
 * read in small windows at full resolution, never as one big canvas. `null` entries: nothing known, use the plain cover.
 */
export async function letterPage(
  bmp: ImageBitmap,
  balloons: MangaBalloon[],
  skipEffects: boolean,
  pageLines: MangaLine[] = [],
  fitsFor?: (b: MangaBalloon) => ((room: Rect, lineHeight: number) => boolean) | undefined,
): Promise<(Lettering | null)[]> {
  const page = { width: bmp.width, height: bmp.height };
  const px = (f: { x: number; y: number; w: number; h: number }): Rect => ({
    x: f.x * page.width,
    y: f.y * page.height,
    w: f.w * page.width,
    h: f.h * page.height,
  });
  const lineSets = balloons.map((b) => (b.sources ?? []).map(px));
  // Which OCR line each source box is (the core hands back the boxes it read), for the caption boxes found per line.
  const same = (a: { x: number; y: number; w: number; h: number }, b: typeof a) =>
    Math.abs(a.x - b.x) < 1e-9 &&
    Math.abs(a.y - b.y) < 1e-9 &&
    Math.abs(a.w - b.w) < 1e-9 &&
    Math.abs(a.h - b.h) < 1e-9;
  const lineOf = (s: { x: number; y: number; w: number; h: number }) =>
    pageLines.findIndex((l) => same(l, s));
  const lineBoxes = pageLines.map(px);
  const usualThickness = thicknessOf(lineSets.flat());
  const out: (Lettering | null)[] = [];
  for (const [k, b] of balloons.entries()) {
    try {
      const lines = lineSets[k]!;
      const text = lines.length ? lines.reduce((a, r) => union(a, r)) : px(b.cover);
      const own = new Set((b.sources ?? []).map(lineOf).filter((i) => i >= 0));
      const captions = [...own]
        .map((i) => pageLines[i]!.region)
        .filter((r) => r?.caption)
        .map((r) => px(r!));
      const caption = captions.length ? captions.reduce(union) : null;
      const others = lineBoxes.filter((_, i) => !own.has(i));
      const win = windowFor(caption ? union(text, caption) : text, page);
      if (win.w < 8 || win.h < 8) {
        out.push(null);
        continue;
      }
      const canvas = new OffscreenCanvas(win.w, win.h);
      const ctx = canvas.getContext('2d', { willReadFrequently: true });
      if (!ctx) {
        out.push(null);
        continue;
      }
      ctx.drawImage(bmp, win.x, win.y, win.w, win.h, 0, 0, win.w, win.h);
      const data = ctx.getImageData(0, 0, win.w, win.h).data;
      const region = crop({ x: win.x, y: win.y, width: win.w, height: win.h, data }, win);
      if (!region) {
        out.push(null);
        continue;
      }
      const plan = planBalloon(region, {
        text,
        lines,
        usualThickness,
        skipEffects,
        page,
        caption,
        others,
        fits: fitsFor?.(b),
      });
      if (plan.skip) {
        out.push({
          skip: true,
          patchUrl: null,
          patch: { x: 0, y: 0, w: 0, h: 0 },
          box: { x: 0, y: 0, w: 0, h: 0 },
          color: '#000',
          plain: '#000',
          stroke: null,
          narration: false,
          thickness: 0,
          maxFont: 0,
          block: false,
          strokePx: 0,
        });
        continue;
      }
      let patchUrl: string | null = null;
      let patch: Rect = { x: 0, y: 0, w: 0, h: 0 };
      if (plan.patch && plan.patch.width > 0 && plan.patch.height > 0) {
        const p = plan.patch;
        const pc = new OffscreenCanvas(p.width, p.height);
        pc.getContext('2d')!.putImageData(
          new ImageData(new Uint8ClampedArray(p.data), p.width, p.height),
          0,
          0,
        );
        patchUrl = URL.createObjectURL(await pc.convertToBlob({ type: 'image/png' }));
        patch = frac({ x: p.x, y: p.y, w: p.width, h: p.height }, page.width, page.height);
      }
      const ink = plan.block
        ? (() => {
            if (plan.coverColor) {
              const c = coverInk(plan.coverColor, plan.thickness);
              return { color: c.color, stroke: { color: c.stroke.color, em: 0 }, px: c.stroke.px };
            }
            const b = chooseBlockInk(plan.look, plan.fill, plan.thickness);
            return {
              color: b.color,
              stroke: b.stroke ? { color: b.stroke.color, em: 0 } : null,
              px: b.stroke?.px ?? 0,
            };
          })()
        : { ...chooseInk(plan.look, plan.fill, plan.thickness), px: 0 };
      out.push({
        skip: false,
        patchUrl,
        patch,
        box: frac(plan.box, page.width, page.height),
        color: css(ink.color),
        plain: css(
          plan.block
            ? plan.coverColor
              ? coverInk(plan.coverColor, plan.thickness).color
              : chooseBlockInk(null, plan.fill, plan.thickness).color
            : chooseInk(null, plan.fill, plan.thickness).color,
        ),
        stroke: ink.stroke ? { color: css(ink.stroke.color), em: ink.stroke.em } : null,
        narration: plan.narration,
        thickness: plan.thickness,
        maxFont: sizeCap(plan.thickness),
        block: plan.block,
        strokePx: ink.px,
      });
    } catch {
      out.push(null);
    }
  }
  return out;
}

/** Frees the object URLs a page's lettering holds. */
export function releaseLettering(items: { letter?: Lettering | null }[]) {
  for (const i of items) if (i.letter?.patchUrl) URL.revokeObjectURL(i.letter.patchUrl);
}

/** The page's pixels in `rect` (page pixels), or null when there are none. */
function pixelsOf(bmp: ImageBitmap, rect: Rect): Region | null {
  const win = windowOf(rect, bmp);
  if (win.w < 8 || win.h < 8) return null;
  const canvas = new OffscreenCanvas(win.w, win.h);
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  if (!ctx) return null;
  ctx.drawImage(bmp, win.x, win.y, win.w, win.h, 0, 0, win.w, win.h);
  return { x: win.x, y: win.y, width: win.w, height: win.h, data: ctx.getImageData(0, 0, win.w, win.h).data };
}

const windowOf = (rect: Rect, page: { width: number; height: number }): Rect => {
  const r = intersect(rect, { x: 0, y: 0, w: page.width, h: page.height });
  const x = Math.floor(r.x);
  const y = Math.floor(r.y);
  return { x, y, w: Math.ceil(r.x + r.w) - x, h: Math.ceil(r.y + r.h) - y };
};

/**
 * Tells apart OCR lines that sit in different (touching) balloons: each line gets a `group`, and the core never joins
 * lines of different groups into one balloon. Each line also gets the `region` it sits in (item 18, 19): its screentone
 * caption box, else its closed balloon; the core joins the lines of one region into one block. Pages whose lines were
 * all looked at are left as they are.
 */
export async function groupLines(bmp: ImageBitmap, lines: MangaLine[]): Promise<MangaLine[]> {
  if (!lines.length || lines.every((l) => l.looked)) return lines;
  const page = { width: bmp.width, height: bmp.height };
  const boxes = lines.map((l) => ({
    x: l.x * page.width,
    y: l.y * page.height,
    w: l.w * page.width,
    h: l.h * page.height,
  }));
  try {
    const regions = boxes.map((box, i): { rect: Rect; caption: boolean } | null => {
      if (!lines[i]!.text.trim()) return null;
      const thick = Math.min(box.w, box.h);
      // A caption box is only looked for on screentone (a ring one line height wide), then in a window around it.
      if (thick >= 4) {
        const near = pixelsOf(bmp, inset(box, -thick, -thick));
        if (near && textured(near, box, thick, boxes)) {
          const reach = Math.max(thick * 10, 200);
          const big = pixelsOf(bmp, inset(box, -reach, -reach));
          const c = big ? captionBox(big, box, thick, boxes) : null;
          if (c) return { rect: c, caption: true };
        }
      }
      const win = windowFor(box, page);
      const reg = pixelsOf(bmp, win);
      const b = reg ? lineBalloon(reg, box, boxes) : null;
      return b ? { rect: b, caption: false } : null;
    });
    const groups = groupByBalloon(boxes, (i) => (regions[i]?.caption ? null : (regions[i]?.rect ?? null)));
    return lines.map((l, i) => {
      const r = regions[i];
      return {
        ...l,
        group: groups[i]!,
        looked: true,
        region: r
          ? {
              x: r.rect.x / page.width,
              y: r.rect.y / page.height,
              w: r.rect.w / page.width,
              h: r.rect.h / page.height,
              caption: r.caption,
            }
          : null,
      };
    });
  } catch {
    return lines.map((l) => ({ ...l, group: 0, region: null, looked: true }));
  }
}
