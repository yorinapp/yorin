/**
 * PDF books (`docs/NOVELS_PLAN.md`, Phase 3): the rules around pdf.js, as plain functions. A PDF is one chapter
 * and its position is a page. The locator is `{"chapter": <chapterKey>, "page": <0-based page index>}` and the
 * progress `(page + 1) / total`, so the last page is 100% and finishes the book. No reflow.
 */

import { THEMES } from '../../../../../shared/novel-reader/src/settings';

export type PdfFit = 'width' | 'page' | 'custom';

export const MIN_ZOOM = 0.25;
export const MAX_ZOOM = 5;
const ZOOM_STEP = 1.25;

/** The locator JSON the reader saves through `novel_save_position`. */
export function pdfLocator(chapterKey: string, page: number): string {
  return JSON.stringify({ chapter: chapterKey, page: Math.max(0, Math.floor(page)) });
}

/** The saved page index, kept inside the document; the first page when there is none (or it is unreadable). */
export function pageFromLocator(locator: string | null, total: number): number {
  let page = 0;
  try {
    const v = locator ? (JSON.parse(locator) as { page?: unknown }) : null;
    if (v && typeof v.page === 'number' && Number.isFinite(v.page)) page = Math.floor(v.page);
  } catch {
    page = 0;
  }
  return clampPage(page, total);
}

export function clampPage(page: number, total: number): number {
  return Math.min(Math.max(0, Math.floor(page)), Math.max(0, total - 1));
}

/** `(page + 1) / total`, 0 for an empty document. */
export function pdfProgress(page: number, total: number): number {
  if (total <= 0) return 0;
  return Math.min(1, (clampPage(page, total) + 1) / total);
}

/** CSS pixels per PDF point for a page of `pageW`×`pageH` points in a `boxW`×`boxH` box. */
export function fitScale(
  fit: PdfFit,
  zoom: number,
  pageW: number,
  pageH: number,
  boxW: number,
  boxH: number,
): number {
  if (pageW <= 0 || pageH <= 0) return 1;
  if (fit === 'custom') return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, zoom));
  const w = Math.max(1, boxW) / pageW;
  const scale = fit === 'width' ? w : Math.min(w, Math.max(1, boxH) / pageH);
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, scale));
}

/** One zoom step in or out from the scale in use (the result is a custom zoom). */
export function zoomStep(scale: number, direction: 1 | -1): number {
  const next = direction === 1 ? scale * ZOOM_STEP : scale / ZOOM_STEP;
  return Math.round(Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, next)) * 1000) / 1000;
}

export function fitLabel(fit: PdfFit, scale: number): string {
  if (fit === 'width') return 'Fit width';
  if (fit === 'page') return 'Fit page';
  return `${Math.round(scale * 100)}%`;
}

// ── Per-book and global view settings ────────────────────────────────────────────────────────────

type Read = Pick<Storage, 'getItem'>;
type Write = Pick<Storage, 'setItem'>;

/** What is remembered for one book: how it fits and the zoom used when the fit is custom. */
export interface PdfBookPrefs {
  fit: PdfFit;
  zoom: number;
}
export const DEFAULT_BOOK_PREFS: PdfBookPrefs = { fit: 'page', zoom: 1 };

const bookKey = (novelId: number) => `yorin.pdf.book.${novelId}`;

function readJson(storage: Read | undefined, key: string): Record<string, unknown> {
  try {
    const raw = storage?.getItem(key);
    const v = raw ? (JSON.parse(raw) as unknown) : null;
    return v && typeof v === 'object' ? (v as Record<string, unknown>) : {};
  } catch {
    return {};
  }
}

/** The fit and zoom saved for this book; the whole page at 100% when it has none. */
export function loadBookPrefs(storage: Read | undefined, novelId: number): PdfBookPrefs {
  const v = readJson(storage, bookKey(novelId));
  const fit: PdfFit = v.fit === 'width' || v.fit === 'custom' || v.fit === 'page' ? v.fit : 'page';
  const zoom = typeof v.zoom === 'number' && Number.isFinite(v.zoom) ? clampZoom(v.zoom) : 1;
  return { fit, zoom };
}

export function saveBookPrefs(storage: Write | undefined, novelId: number, p: PdfBookPrefs) {
  try {
    storage?.setItem(bookKey(novelId), JSON.stringify({ fit: p.fit, zoom: clampZoom(p.zoom) }));
  } catch {
    /* private mode: nothing is kept */
  }
}

export function clampZoom(z: number): number {
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, z));
}

export type PdfSpread = 'auto' | 'off' | 'on';
export type PdfLayout = 'paged' | 'scroll';
export type PdfTheme = 'paper' | 'sepia' | 'night' | 'black';
export const PDF_THEMES: PdfTheme[] = ['paper', 'sepia', 'night', 'black'];

/** How every PDF is shown (the same for all books, like the reader's own look). */
export interface PdfViewPrefs {
  layout: PdfLayout;
  spread: PdfSpread;
  /** Page 1 stays alone, so the pairs fall as in a printed book. */
  coverAlone: boolean;
  theme: PdfTheme;
  /** 0.5 to 1.2; 1 leaves the page as it is. */
  brightness: number;
  /** Trim blank margins (paged layout). */
  crop: boolean;
}
export const DEFAULT_VIEW_PREFS: PdfViewPrefs = {
  layout: 'paged',
  spread: 'auto',
  coverAlone: true,
  theme: 'paper',
  brightness: 1,
  crop: false,
};
const VIEW_KEY = 'yorin.pdf.view';

export function loadViewPrefs(storage: Read | undefined): PdfViewPrefs {
  const v = readJson(storage, VIEW_KEY);
  const d = DEFAULT_VIEW_PREFS;
  return {
    layout: v.layout === 'scroll' ? 'scroll' : 'paged',
    spread: v.spread === 'off' || v.spread === 'on' ? v.spread : 'auto',
    coverAlone: typeof v.coverAlone === 'boolean' ? v.coverAlone : d.coverAlone,
    theme: PDF_THEMES.includes(v.theme as PdfTheme) ? (v.theme as PdfTheme) : d.theme,
    brightness:
      typeof v.brightness === 'number' && Number.isFinite(v.brightness)
        ? Math.min(1.2, Math.max(0.5, v.brightness))
        : d.brightness,
    crop: typeof v.crop === 'boolean' ? v.crop : d.crop,
  };
}

export function saveViewPrefs(storage: Write | undefined, p: PdfViewPrefs) {
  try {
    storage?.setItem(VIEW_KEY, JSON.stringify(p));
  } catch {
    /* private mode */
  }
}

// ── Spreads ───────────────────────────────────────────────────────────────────────────────────────

/** Whether two pages show side by side: always, never, or when the window is clearly wider than tall. */
export function useSpread(mode: PdfSpread, boxW: number, boxH: number, total: number): boolean {
  if (total < 2 || mode === 'off') return false;
  if (mode === 'on') return true;
  return boxW >= 900 && boxW >= boxH * 1.3;
}

/** The page indexes shown together with `page`: one, or a pair (page 1 alone when `cover`). */
export function spreadPages(page: number, total: number, spread: boolean, cover: boolean): number[] {
  const p = clampPage(page, total);
  if (!spread || total < 2) return [p];
  if (cover && p === 0) return [0];
  const first = cover ? p - ((p - 1) % 2) : p - (p % 2);
  return first + 1 < total ? [first, first + 1] : [first];
}

/** The first page of the spread before or after the one holding `page`; unchanged at either end. */
export function spreadStep(
  page: number,
  total: number,
  spread: boolean,
  cover: boolean,
  dir: 'next' | 'prev',
): number {
  const cur = spreadPages(page, total, spread, cover);
  if (dir === 'next') return clampPage((cur[cur.length - 1] ?? 0) + 1, total);
  const before = clampPage((cur[0] ?? 0) - 1, total);
  return spreadPages(before, total, spread, cover)[0] ?? 0;
}

// ── Margins ───────────────────────────────────────────────────────────────────────────────────────

/** A part of a page as fractions of its width and height. */
export interface Rect {
  x0: number;
  y0: number;
  x1: number;
  y1: number;
}
export const FULL: Rect = { x0: 0, y0: 0, x1: 1, y1: 1 };

/**
 * The area of a rendered page (RGBA pixels on white) that holds ink: everything outside it is blank margin. A row or
 * column counts when at least two pixels are clearly darker than paper, so a stray speck does not hold the margin.
 * Blank pages and pages that would lose almost nothing give the whole page. Padded by 1.5% so glyphs never touch.
 */
export function cropRect(data: ArrayLike<number>, w: number, h: number): Rect {
  if (w < 8 || h < 8 || data.length < w * h * 4) return FULL;
  const rows = new Uint32Array(h);
  const cols = new Uint32Array(w);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 4;
      const lo = Math.min(data[i] as number, data[i + 1] as number, data[i + 2] as number);
      if ((data[i + 3] as number) > 16 && lo < 215) {
        rows[y]!++;
        cols[x]!++;
      }
    }
  }
  const first = (a: Uint32Array) => a.findIndex((n) => n >= 2);
  const last = (a: Uint32Array) => {
    for (let i = a.length - 1; i >= 0; i--) if ((a[i] as number) >= 2) return i;
    return -1;
  };
  const x0 = first(cols);
  const x1 = last(cols);
  const y0 = first(rows);
  const y1 = last(rows);
  if (x0 < 0 || y0 < 0 || x1 <= x0 || y1 <= y0) return FULL;
  const pad = 0.015;
  const r: Rect = {
    x0: Math.max(0, x0 / w - pad),
    y0: Math.max(0, y0 / h - pad),
    x1: Math.min(1, (x1 + 1) / w + pad),
    y1: Math.min(1, (y1 + 1) / h + pad),
  };
  const kept = (r.x1 - r.x0) * (r.y1 - r.y0);
  // A page that is nearly all ink, or one with a lone mark in a corner, is shown whole.
  if (kept > 0.96 || r.x1 - r.x0 < 0.2 || r.y1 - r.y0 < 0.2) return FULL;
  return r;
}

/** The part of the page that is shown: its own area, or the whole page when cropping is off. */
export function visibleRect(rect: Rect | undefined, crop: boolean): Rect {
  return crop && rect ? rect : FULL;
}

/** The size of a page's visible part in PDF points. */
export function croppedSize(w: number, h: number, r: Rect): { w: number; h: number } {
  return { w: Math.max(1, w * (r.x1 - r.x0)), h: Math.max(1, h * (r.y1 - r.y0)) };
}

/** A spread's pages share their top and bottom, so the two sheets stay level; each keeps its own sides. */
export function levelRects(rects: Rect[]): Rect[] {
  if (rects.length < 2) return rects;
  const y0 = Math.min(...rects.map((r) => r.y0));
  const y1 = Math.max(...rects.map((r) => r.y1));
  return rects.map((r) => ({ ...r, y0, y1 }));
}

// ── Looks ─────────────────────────────────────────────────────────────────────────────────────────

/** The CSS filter for the page bitmap: Night and Black invert and turn the hue back so photos stay plausible. */
export function pageFilter(theme: PdfTheme, brightness: number): string {
  const parts: string[] = [];
  if (theme === 'sepia') parts.push('sepia(0.38)', 'saturate(1.1)');
  else if (theme === 'night') parts.push('invert(0.9)', 'hue-rotate(180deg)');
  else if (theme === 'black') parts.push('invert(1)', 'hue-rotate(180deg)');
  const b = Math.min(1.2, Math.max(0.5, brightness));
  if (Math.abs(b - 1) > 0.005) parts.push(`brightness(${b.toFixed(2)})`);
  return parts.join(' ') || 'none';
}

/** The desk and ink colours of a theme (the reader's own), or none for Paper, which keeps the reader's. */
export function themeDesk(theme: PdfTheme): { bg: string; fg: string } | null {
  return theme === 'paper' ? null : THEMES[theme];
}

// ── Position in the scroll layout ─────────────────────────────────────────────────────────────────

/** The top edge of every page in a column with `gap` between pages. */
export function pageTops(heights: number[], gap: number): number[] {
  const tops: number[] = [];
  let y = 0;
  for (const h of heights) {
    tops.push(y);
    y += h + gap;
  }
  return tops;
}

/** The page under a scroll position `y` (the last page whose top is at or above it). */
export function pageAtOffset(tops: number[], y: number): number {
  let lo = 0;
  let hi = tops.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if ((tops[mid] as number) <= y) lo = mid;
    else hi = mid - 1;
  }
  return Math.max(0, lo);
}

/** "p. 12 / 340 · 3%", or "pp. 12–13 / 340 · 3%" when two pages are shown. */
export function statusLine(pages: number[], total: number): string {
  if (!total || !pages.length) return '';
  const a = (pages[0] as number) + 1;
  const b = (pages[pages.length - 1] as number) + 1;
  const pct = Math.floor(pdfProgress(b - 1, total) * 100);
  return `${a === b ? 'p.' : 'pp.'} ${a === b ? a : `${a}–${b}`} / ${total} · ${pct}%`;
}

// ── Outline ───────────────────────────────────────────────────────────────────────────────────────

/** An outline node as pdf.js gives it. */
export interface RawOutline {
  title: string;
  dest: string | unknown[] | null;
  items?: RawOutline[];
}
export interface OutlineEntry {
  title: string;
  /** 0-based page index. */
  page: number;
  depth: number;
}

/**
 * The outline flattened in reading order with its depth; `resolve` turns a destination into a page index (or null,
 * and then the entry is dropped but its children are kept, one level up). Titles are trimmed and blanks skipped.
 */
export async function outlineEntries(
  nodes: RawOutline[] | null | undefined,
  resolve: (dest: string | unknown[]) => Promise<number | null>,
  total: number,
  depth = 0,
): Promise<OutlineEntry[]> {
  const out: OutlineEntry[] = [];
  for (const n of nodes ?? []) {
    const title = (n.title ?? '').replace(/\s+/g, ' ').trim();
    let page: number | null = null;
    if (n.dest) {
      try {
        page = await resolve(n.dest);
      } catch {
        page = null;
      }
    }
    const shown = !!title && page != null && page >= 0 && page < total;
    if (shown) out.push({ title, page: page as number, depth });
    out.push(...(await outlineEntries(n.items, resolve, total, shown ? depth + 1 : depth)));
  }
  return out;
}

// ── Search ────────────────────────────────────────────────────────────────────────────────────────

export const MIN_SEARCH = 2;
const fold = (s: string) => s.normalize('NFKD').replace(/[̀-ͯ]/g, '').toLowerCase();

/** The text items of one page that contain `query` (case and accents ignored), as indexes. */
export function matchItems(items: string[], query: string): number[] {
  const q = fold(query.trim());
  if (q.length < MIN_SEARCH) return [];
  const out: number[] = [];
  items.forEach((s, i) => {
    if (fold(s).includes(q)) out.push(i);
  });
  return out;
}

export interface PdfHit {
  page: number;
  item: number;
}

/** The hit after or before `current` (wrapping), or the first when there is no current one. */
export function stepHit(hits: PdfHit[], current: number, dir: 1 | -1): number {
  if (!hits.length) return -1;
  if (current < 0) return dir === 1 ? 0 : hits.length - 1;
  return (current + dir + hits.length) % hits.length;
}

/** The first hit on or after `page` (so a search starts where the reader is), else the first one. */
export function firstHitFrom(hits: PdfHit[], page: number): number {
  if (!hits.length) return -1;
  const i = hits.findIndex((h) => h.page >= page);
  return i < 0 ? 0 : i;
}
