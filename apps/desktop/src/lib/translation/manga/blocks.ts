/**
 * Where a block of lettering goes when there is no closed balloon (screentone captions, free text on art or paper)
 * and how big it is: a port of the iOS `TranslationManga.letteringRoom` / `fitBlock` (`MangaBlocks.swift`, lettering
 * items 19 to 21). The OCR lines of one caption are joined into one block by the core (`yorin-translate` `blocks.rs`).
 * Rectangles are page pixels.
 */
import type { Rect } from './ink';

/** Free text's room: its box grown by this share of its width and height. */
export const FREE_TEXT_GROWTH = 0.15;
/** Caption room: the box inset by this many line heights (at least 2 px). */
export const CAPTION_INSET = 0.25;
/** The smallest size, as a share of the original line height. */
export const MIN_SIZE_SHARE = 0.45;

export type BlockFit = {
  size: number;
  lines: string[];
  /** Even the smallest size did not fit: the caller clips to the room. */
  overflow: boolean;
};

/**
 * Where a block on a box, tone or art is lettered (item 19): the caption box inset by a quarter line height, never
 * smaller than the text itself inside it; with no box, the text's own box grown by 15%.
 */
export function letteringRoom(text: Rect, caption: Rect | null, lineHeight: number): Rect {
  if (!caption) {
    const gw = text.w * FREE_TEXT_GROWTH;
    const gh = text.h * FREE_TEXT_GROWTH;
    return { x: text.x - gw / 2, y: text.y - gh / 2, w: text.w + gw, h: text.h + gh };
  }
  const d = Math.max(2, CAPTION_INSET * lineHeight);
  const inset = {
    x: caption.x + d,
    y: caption.y + d,
    w: Math.max(0, caption.w - 2 * d),
    h: Math.max(0, caption.h - 2 * d),
  };
  const x0 = Math.max(caption.x, Math.min(inset.x, text.x));
  const y0 = Math.max(caption.y, Math.min(inset.y, text.y));
  const x1 = Math.min(caption.x + caption.w, Math.max(inset.x + inset.w, text.x + text.w));
  const y1 = Math.min(caption.y + caption.h, Math.max(inset.y + inset.h, text.y + text.h));
  return { x: x0, y: y0, w: Math.max(0, x1 - x0), h: Math.max(0, y1 - y0) };
}

const isCjk = (c: string) => {
  const n = c.codePointAt(0) ?? 0;
  return (
    (n >= 0x3000 && n <= 0x30ff) ||
    (n >= 0x3400 && n <= 0x4dbf) ||
    (n >= 0x4e00 && n <= 0x9fff) ||
    (n >= 0xff00 && n <= 0xffef)
  );
};

/**
 * Greedy wrap by measured width; `null` when a word is wider than the line (unless `cut`, then it stands alone).
 * Text without spaces in CJK breaks between any two characters.
 */
export function wrapMeasured(
  text: string,
  width: number,
  size: number,
  measure: (line: string, size: number) => number,
  cut = false,
): string[] | null {
  const out: string[] = [];
  for (const raw of text.split(/\r?\n/)) {
    const para = raw.trim();
    if (!para) continue;
    const cjk = !para.includes(' ') && [...para].some(isCjk);
    const words = cjk ? [...para] : para.split(' ').filter(Boolean);
    const joiner = cjk ? '' : ' ';
    let current = '';
    for (const word of words) {
      const candidate = current ? current + joiner + word : word;
      if (measure(candidate, size) <= width + 1e-9) {
        current = candidate;
        continue;
      }
      if (current) out.push(current);
      if (measure(word, size) > width + 1e-9 && !cut) return null;
      current = word;
    }
    if (current) out.push(current);
  }
  return out;
}

/**
 * One size for the whole block (items 19, 21): start at the original line height (or the reader's fixed size), wrap by
 * the real width (`measure(line, size)`), and shrink 3% at a time, re-wrapping, until the lines fit `width` x `height`
 * at `spacing` x size each. Never below 0.45 x the original line height: then `overflow`.
 */
export function fitBlock(
  text: string,
  width: number,
  height: number,
  original: number,
  measure: (line: string, size: number) => number,
  opts: { fixedSize?: number | null; spacing?: number } = {},
): BlockFit {
  const spacing = opts.spacing ?? 1.12;
  const target = Math.max(1, opts.fixedSize ?? original);
  const smallest = Math.min(target, Math.max(1, MIN_SIZE_SHARE * original));
  let size = target;
  for (;;) {
    const lines = wrapMeasured(text, width, size, measure);
    if (lines && lines.length * size * spacing <= height + 1e-9) return { size, lines, overflow: false };
    if (size <= smallest) break;
    size = Math.max(smallest, size - Math.max(0.5, size * 0.03));
  }
  return {
    size: smallest,
    lines: wrapMeasured(text, width, smallest, measure, true) ?? [text],
    overflow: true,
  };
}

/** Whether the block fits `room` at its starting size (the original line height or the fixed size): no shrinking needed. */
export function fitsAtTarget(
  text: string,
  room: Rect,
  lineHeight: number,
  measure: (line: string, size: number) => number,
  fixedSize?: number | null,
): boolean {
  const fit = fitBlock(text, room.w, room.h, lineHeight, measure, { fixedSize });
  return !fit.overflow && fit.size >= (fixedSize ?? lineHeight) - 1e-6;
}
