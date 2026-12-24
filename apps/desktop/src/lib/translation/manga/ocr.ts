import { liveTextApi } from '$lib/reader/livetext/api';
import { isTauri } from '$lib/platform';
import { translationApi } from '../index';
import type { MangaLine, OcrSet } from '../types';

/** The page can't be read until a one-time download is made. */
export class OcrNeeds extends Error {
  constructor(
    /** `set`: Tesseract language data for `id`; `live`: the app's Latin text models. */
    readonly kind: 'set' | 'live',
    readonly id: string,
    readonly bytes: number,
    readonly title: string,
  ) {
    super(`Reading text needs a one-time download (${Math.round(bytes / 1_000_000)} MB)`);
  }
}

/** Which Tesseract set reads a source language, if any. */
export function setFor(source: string): string | null {
  if (source === 'ja') return 'ja';
  if (source === 'ko') return 'ko';
  if (source === 'zh' || source === 'zh-Hans') return 'zh-Hans';
  if (source === 'zh-Hant') return 'zh-Hant';
  return null;
}

const CJK = /[\u3000-ヿ㐀-䶿一-鿿＀-￯가-힯]/;

/** Tesseract spaces out CJK characters and leaves stray marks: join them, drop what is not text. */
export function cleanLine(text: string): string {
  const chars = [...text.replace(/\s+/g, ' ').trim()];
  let out = '';
  chars.forEach((c, i) => {
    if (c === ' ' && CJK.test(chars[i - 1] ?? '') && CJK.test(chars[i + 1] ?? '')) return;
    out += c;
  });
  return out;
}

/**
 * Tesseract reads a few marks of a Japanese page as Latin letters ("!" as "Il", a column cut short as "AR") and a
 * lone "I" as "|". With Japanese on the page, short Latin scraps at the edge of a Japanese line are marks, and a
 * short Latin line on its own is noise.
 */
export function denoise(lines: MangaLine[]): MangaLine[] {
  const cjkOn = lines.some((l) => CJK.test(l.text));
  const out: MangaLine[] = [];
  for (const l of lines) {
    let text = l.text.replace(/\|/g, 'I');
    if (cjkOn && CJK.test(text)) {
      text = text
        .replace(/(?<=[^\sA-Za-z])(?:Il|lI|I!|l!|!l)$/, '!')
        .replace(/(?<=[^\sA-Za-z])[A-Za-z]{1,3}$/, '');
      text = text.replace(/^[A-Za-z]{1,2}(?=[^\sA-Za-z])/, '').trim();
    } else if (cjkOn && [...text].filter((c) => /[A-Za-z]/.test(c)).length <= 2 && !/\s/.test(text)) {
      continue;
    }
    if (text) out.push({ ...l, text });
  }
  return out;
}

/** Whether a recognised line is worth keeping: some letters, digits or CJK, not just marks. */
export function worthKeeping(text: string, confidence: number): boolean {
  if (confidence < 0.2) return false;
  const letters = [...text].filter((c) => /[\p{L}\p{N}]/u.test(c)).length;
  return letters >= 1 && letters * 2 >= [...text].filter((c) => c !== ' ').length;
}

type TessWorker = {
  setParameters(p: Record<string, string>): Promise<unknown>;
  recognize(
    image: Blob,
    options?: object,
    output?: object,
  ): Promise<{
    data: {
      blocks?: {
        paragraphs: {
          lines: {
            text: string;
            confidence: number;
            bbox: { x0: number; y0: number; x1: number; y1: number };
          }[];
        }[];
      }[];
    };
  }>;
  terminate(): Promise<unknown>;
};

/** A browser run with the language data served at /tessdata (the test harness); the plain browser mock has none. */
const tessdataInBrowser = () => (window as unknown as { __yorinTessdata?: boolean }).__yorinTessdata === true;

const assetBase = () =>
  /windows/i.test(navigator.userAgent) ? 'http://yorin.localhost/' : 'yorin://localhost/';

/** Set while a page is being read: where the worker's own errors (a missing data file) go, so they fail the page. */
let onWorkerError: ((e: Error) => void) | null = null;

/** Runs a Tesseract call so that a worker error or a hang fails the page instead of waiting for ever. */
async function guarded<T>(work: () => Promise<T>): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      work(),
      new Promise<never>((_, reject) => {
        onWorkerError = reject;
        timer = setTimeout(() => reject(new Error('Reading the page took too long.')), 120_000);
      }),
    ]);
  } catch (e) {
    // A worker that failed is not reused.
    const l = loaded;
    loaded = null;
    void l?.worker.then((w) => w.terminate()).catch(() => {});
    throw e;
  } finally {
    clearTimeout(timer);
    onWorkerError = null;
  }
}

let loaded: { langs: string; worker: Promise<TessWorker> } | null = null;
let idle: ReturnType<typeof setTimeout> | undefined;

async function workerFor(langs: string): Promise<TessWorker> {
  clearTimeout(idle);
  if (loaded && loaded.langs !== langs) {
    void loaded.worker.then((w) => w.terminate());
    loaded = null;
  }
  loaded ??= {
    langs,
    worker: (async () => {
      const url = '/tesseract/tesseract.esm.min.js'; // a vendored file in static/, not part of the bundle
      const mod = (await import(/* @vite-ignore */ url)) as {
        default: { createWorker: (langs: string[], oem: number, options: object) => Promise<TessWorker> };
      };
      const w = await mod.default.createWorker(langs.split('+'), 1, {
        workerPath: '/tesseract/worker.min.js',
        corePath: '/tesseract',
        langPath: isTauri ? `${assetBase()}tessdata` : '/tessdata',
        gzip: false,
        cacheMethod: 'none',
        errorHandler: (e: unknown) => onWorkerError?.(e instanceof Error ? e : new Error(String(e))),
      });
      // Sparse text: balloons are scattered over the page, and vertical Japanese is found among them.
      await w.setParameters({ tessedit_pageseg_mode: '12', preserve_interword_spaces: '1' });
      return w;
    })(),
  };
  const w = loaded.worker.catch((e) => {
    loaded = null;
    throw e;
  });
  // Free the engine (about 100 MB) a minute after the last page.
  idle = setTimeout(() => {
    const l = loaded;
    loaded = null;
    void l?.worker.then((x) => x.terminate()).catch(() => {});
  }, 60_000);
  return w;
}

/** A page as the reader decoded it. */
export type PageImage = { src: string; blob: Blob; width: number; height: number };

export type PageRead = { lines: MangaLine[]; width: number; height: number };

/** Reads a page with Tesseract (Japanese, Chinese, Korean and English together), offline. */
export async function readWithTesseract(
  { blob, width, height }: PageImage,
  langs: string,
): Promise<PageRead> {
  const r = await guarded(async () => (await workerFor(langs)).recognize(blob, {}, { blocks: true }));
  const lines: MangaLine[] = [];
  for (const b of r.data.blocks ?? [])
    for (const p of b.paragraphs)
      for (const l of p.lines) {
        const text = cleanLine(l.text);
        const confidence = l.confidence / 100;
        if (!worthKeeping(text, confidence)) continue;
        lines.push({
          x: l.bbox.x0 / width,
          y: l.bbox.y0 / height,
          w: (l.bbox.x1 - l.bbox.x0) / width,
          h: (l.bbox.y1 - l.bbox.y0) / height,
          text,
          confidence,
        });
      }
  return { lines: denoise(lines), width, height };
}

/** Reads a page with the app's own models (Latin script): fast. */
export async function readWithLiveText({ src, width, height }: PageImage): Promise<PageRead> {
  const status = await liveTextApi.status();
  if (!status.ready) throw new OcrNeeds('live', 'live', status.downloadBytes, 'Text on pages');
  const found = await liveTextApi.read(src);
  return {
    lines: found.map((l) => ({ x: l.x, y: l.y, w: l.w, h: l.h, text: l.text, confidence: 0.9 })),
    width,
    height,
  };
}

/**
 * Reads a page's text. The source language picks the engine: Japanese, Chinese and Korean (and "Detect", when that
 * data is there) use Tesseract; other languages the app's own Latin models. "Fast" reading prefers those models
 * when the language allows.
 */
export async function readPage(
  page: PageImage,
  source: string,
  ocr: 'fast' | 'accurate',
  sets: OcrSet[],
): Promise<PageRead> {
  const wanted = setFor(source);
  if (!isTauri && !tessdataInBrowser()) return readWithLiveText(page);
  if (wanted) {
    const set = sets.find((s) => s.id === wanted);
    if (!set) throw new Error(`No text reading for ${source}`);
    if (!set.installed) throw new OcrNeeds('set', set.id, set.bytes, set.name);
    return readWithTesseract(page, set.langs);
  }
  if (source === 'auto' && ocr === 'accurate') {
    const ja = sets.find((s) => s.id === 'ja' && s.installed);
    if (ja) return readWithTesseract(page, ja.langs);
  }
  return readWithLiveText(page);
}

export const ocrSets = () => translationApi.ocrSets();
