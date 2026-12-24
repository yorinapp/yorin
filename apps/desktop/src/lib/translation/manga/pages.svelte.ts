import { SvelteSet } from 'svelte/reactivity';
import { failureText } from '../format';
import { translationApi } from '../index';
import { AUTO, translation } from '../store.svelte';
import type { Failure, MangaBalloon, MangaLine, OcrSet } from '../types';
import { liveTextApi } from '$lib/reader/livetext/api';
import { swatches, type Swatch } from './colours';
import { groupLines, letterPage, releaseLettering, type Lettering } from './letter';
import { OcrNeeds, readPage } from './ocr';
import { fitsAtTarget } from './blocks';
import { fontStack, loadStyle, saveStyle, type LetterStyle } from './style';

export type { LetterStyle };
export { defaultStyle } from './style';

/** `letter`: how the balloon is lettered over the page's pixels; null falls back to a plain cover. */
export type Placed = MangaBalloon & Swatch & { letter: Lettering | null };

export type PageState = {
  phase: 'queued' | 'reading' | 'translating' | 'done' | 'failed' | 'needsData';
  balloons: Placed[];
  error: Failure | null;
  needs: OcrNeeds | null;
  /** The page image's height in pixels (what the balloons' font sizes are in). */
  height: number;
  width: number;
};

/** What the controller needs from the reader. */
export interface MangaHost {
  /** The chapter's pages in order: `src` is the image address, `key` what results are kept under. */
  pages(): { src: string; key: string }[];
  /** Indices of the pages on screen, first is the one being read. */
  current(): number[];
  mode(): 'manga' | 'comic' | 'webtoon';
  toast(t: { title: string; detail?: string; tone?: 'danger' | 'default' }): void;
}

/** A page as a bitmap; vector pages (SVG, in the browser mock) go through an image element. */
async function decodeImage(blob: Blob): Promise<ImageBitmap> {
  try {
    return await createImageBitmap(blob);
  } catch {
    const url = URL.createObjectURL(blob);
    try {
      const img = new Image();
      img.src = url;
      await img.decode();
      return await createImageBitmap(img, {
        resizeWidth: img.naturalWidth || 800,
        resizeHeight: img.naturalHeight || 1200,
      });
    } finally {
      URL.revokeObjectURL(url);
    }
  }
}

const blank = (phase: PageState['phase'], height = 1, width = 1): PageState => ({
  phase,
  balloons: [],
  error: null,
  needs: null,
  height,
  width,
});

/**
 * Translation of the pages of the open chapter ("Translate pages"). The page on screen goes first, then a few ahead
 * (`translation.manga.ahead`), one at a time, so at most one page is decoded at once; what stays is the layout of
 * each page (a few KB), kept on disk by the core. The original is never touched: the overlay covers it.
 */
export class MangaTranslation {
  /** Translating this chapter. */
  active = $state(false);
  show = $state<'translated' | 'original'>('translated');
  /** `page`: only the page on screen; `chapter`: every page, in reading order; `reading`: a few ahead (Settings). */
  scope = $state<'page' | 'chapter' | 'reading'>('reading');
  pages = $state<Record<string, PageState>>({});
  style = $state<LetterStyle>(loadStyle());
  /** The OCR data sets, for "Reading text needs a download". */
  sets = $state<OcrSet[]>([]);
  /** Counts up when a page needs a download: the reader opens the popover that offers it. */
  promptData = $state(0);
  #host: MangaHost;
  #running = false;
  #epoch = 0;
  #fresh = new SvelteSet<string>();

  constructor(host: MangaHost) {
    this.#host = host;
  }

  setStyle(patch: Partial<LetterStyle>) {
    this.style = saveStyle(patch);
  }

  get doneCount() {
    return Object.values(this.pages).filter((p) => p.phase === 'done').length;
  }

  get failedPage() {
    return Object.values(this.pages).find((p) => p.phase === 'failed' || p.phase === 'needsData');
  }

  stateOf(src: string): PageState | undefined {
    return this.pages[src];
  }

  async refreshSets() {
    this.sets = await translationApi.ocrSets().catch(() => this.sets);
  }

  /** Starts translating: the page on screen and the ones after it. */
  async start(
    show: 'translated' | 'original' = 'translated',
    scope: 'page' | 'chapter' | 'reading' = 'reading',
  ) {
    await translation.load();
    await this.refreshSets();
    this.active = true;
    this.show = show;
    this.scope = scope;
    this.#epoch++;
    this.ensure();
  }

  stop() {
    this.active = false;
    this.#epoch++;
  }

  setShow(show: 'translated' | 'original') {
    this.show = show;
    if (show === 'translated' && this.active) this.ensure();
  }

  /** Queues the page on screen and the next few (call when the page changes). */
  ensure() {
    if (!this.active) return;
    void this.#run();
  }

  #release(src: string) {
    releaseLettering(this.pages[src]?.balloons ?? []);
  }

  async retranslatePage(src: string) {
    this.#fresh.add(src);
    this.#release(src);
    this.pages[src] = blank('queued');
    this.ensure();
  }

  async retranslateChapter() {
    for (const p of this.#host.pages()) {
      this.#fresh.add(p.src);
      this.#release(p.src);
      if (this.pages[p.src]) this.pages[p.src] = blank('queued');
    }
    this.ensure();
  }

  /** The wanted pages in the order they are done. */
  #wanted() {
    const all = this.#host.pages();
    const cur = this.#host.current();
    const first = cur.length ? Math.min(...cur) : 0;
    const ahead =
      this.scope === 'page'
        ? 0
        : this.scope === 'chapter'
          ? all.length
          : (translation.settings?.mangaAhead ?? 2);
    const idx: number[] = [...cur];
    const last = cur.length ? Math.max(...cur) : first;
    for (let i = last + 1; i <= last + ahead; i++) idx.push(i);
    return idx
      .map((i) => all[i])
      .filter((p): p is { src: string; key: string } => !!p)
      .filter((p) => {
        const st = this.pages[p.src];
        return !st || st.phase === 'queued' || (st.phase === 'needsData' && !st.needs);
      });
  }

  async #run() {
    if (this.#running) return;
    this.#running = true;
    const epoch = this.#epoch;
    try {
      for (
        let next = this.#wanted()[0];
        next && this.active && epoch === this.#epoch;
        next = this.#wanted()[0]
      )
        await this.#page(next, epoch);
    } finally {
      this.#running = false;
    }
  }

  async #page(p: { src: string; key: string }, epoch: number) {
    const s = translation.settings;
    const source = s?.source ?? AUTO;
    const target = translation.target;
    const fresh = this.#fresh.delete(p.src);
    this.#release(p.src);
    this.pages[p.src] = blank('reading');
    let bmp: ImageBitmap | null = null;
    try {
      // One page is decoded at a time and closed at the end: the reader keeps only the layout.
      const blob = await (await fetch(p.src)).blob();
      bmp = await decodeImage(blob);
      const size = { width: bmp.width, height: bmp.height };
      const ask = (lines: MangaLine[] | null, layoutOnly = false) =>
        translationApi.mangaPage({
          pageKey: p.key,
          ...size,
          lines,
          mode: this.#host.mode(),
          source,
          target,
          fresh,
          layoutOnly,
        });
      // The core keeps the text it read: Retranslate and a second visit read nothing again.
      this.pages[p.src] = blank('translating');
      const kept = await ask(null, true);
      let lines = kept.lines ?? [];
      if (kept.needsOcr) {
        this.pages[p.src] = blank('reading');
        const read = await readPage(
          { src: p.src, blob, ...size },
          source,
          (s?.mangaOcr as 'fast' | 'accurate') ?? 'accurate',
          this.sets,
        );
        if (epoch !== this.#epoch) return;
        lines = read.lines;
      }
      // Touching balloons are told apart by their pixels before anything is translated.
      lines = await groupLines(bmp, lines);
      if (epoch !== this.#epoch) return;
      this.pages[p.src] = blank('translating');
      const out = await ask(lines);
      if (epoch !== this.#epoch) return;
      const sw = swatches(
        bmp,
        out.balloons.map((b) => b.cover),
      );
      // Sound effects stay as drawn only while "skip unsure text" is on (a minimum confidence above 0).
      const letters = await letterPage(bmp, out.balloons, (s?.mangaMinConfidence ?? 0.5) > 0, lines, (b) => {
        if (b.translated === null) return undefined;
        const text = b.translated;
        const face = fontStack(s?.mangaFont ?? '');
        const ctx = document.createElement('canvas').getContext('2d');
        const measure = (line: string, size: number) => {
          if (!ctx) return line.length * size * 0.55;
          ctx.font = `${this.style.weight} ${size}px ${face}`;
          return ctx.measureText(line).width;
        };
        const fixed = this.style.fixed > 0 ? (this.style.fixed * size.width) / 390 : null;
        return (room, lineHeight) =>
          fitsAtTarget(text, room, lineHeight, measure, fixed ?? lineHeight * this.style.size);
      });
      if (epoch !== this.#epoch) {
        releaseLettering(letters.map((l) => ({ letter: l })));
        return;
      }
      const balloons: Placed[] = out.balloons.map((b, i) => ({
        ...b,
        ...sw[i]!,
        letter: letters[i] ?? null,
      }));
      const complete = !out.error && balloons.every((b) => b.translated !== null);
      this.pages[p.src] = {
        phase: complete ? 'done' : 'failed',
        balloons,
        error: out.error,
        needs: null,
        height: size.height,
        width: size.width,
      };
      if (!complete)
        this.#failed(out.error ?? { code: 'other', message: 'Part of the page was not translated.' });
    } catch (e) {
      if (epoch !== this.#epoch) return;
      if (e instanceof OcrNeeds) {
        this.pages[p.src] = { ...blank('needsData'), needs: e };
        this.promptData++;
      } else {
        const f = { code: 'other', message: e instanceof Error ? e.message : String(e) };
        this.pages[p.src] = { ...blank('failed'), error: f };
        this.#failed(f);
      }
    } finally {
      bmp?.close();
    }
  }

  #notified = 0;
  #failed(f: Failure) {
    // One toast per few seconds, not one per page.
    if (Date.now() - this.#notified < 8000) return;
    this.#notified = Date.now();
    this.#host.toast({
      title: 'Page translation stopped',
      detail: failureText(f.code, f.message),
      tone: 'danger',
    });
  }

  /** Download the reading data (a Tesseract set or the app's own text models), then go on. */
  async downloadData(need: OcrNeeds, onProgress: (f: number) => void) {
    if (need.kind === 'live') {
      await liveTextApi.download(onProgress);
    } else {
      const off = await translationApi.onOcrProgress(
        (p) => p.id === need.id && onProgress(p.total ? p.done / p.total : 0),
      );
      try {
        await translationApi.ocrDownload(need.id);
      } finally {
        void off();
      }
    }
    await this.refreshSets();
    for (const [k, st] of Object.entries(this.pages))
      if (st.phase === 'needsData') this.pages[k] = blank('queued');
    this.ensure();
  }

  /** Try again the pages that failed. */
  retryFailed() {
    for (const [k, st] of Object.entries(this.pages))
      if (st.phase === 'failed' || st.phase === 'needsData') this.pages[k] = blank('queued');
    this.ensure();
  }
}
