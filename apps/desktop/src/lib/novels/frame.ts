import { isTauri } from '$lib/platform';
import { novelFonts, type NovelPrefs } from './prefs';
import { novelsApi } from './index';

/** A voice the reader's web view offers (`ttsVoices`). */
export interface VoiceInfo {
  id: string;
  name: string;
  lang: string;
  default: boolean;
}

type ChapterKey = string | number;

/** Messages the shared reader sends (`shared/novel-reader/README.md`, "Reader to host"). */
export type ReaderMessage =
  | { type: 'ready' }
  | {
      type: 'position';
      locator: { chapter: ChapterKey; block: number; offset: number; progression: number };
      /** 0-based screen and the number of screens in the chapter. */
      page: number;
      pages: number;
      progress: number;
      wordsLeft: number;
      /** The measured reading pace, words per minute. */
      wpm: number;
      minutesLeft: number;
      /** The page on view holds a bookmark. */
      bookmarked?: boolean;
      /** Estimated page of the whole book and pages in all, and the words on one page of this layout. */
      bookPage?: number;
      bookPages?: number;
      wordsPerPage?: number;
    }
  | { type: 'chapterEnd'; chapter: ChapterKey }
  | { type: 'chapterStart'; chapter: ChapterKey }
  | { type: 'tapCentre' }
  | { type: 'linkTapped'; href: string; external: boolean; chapter: ChapterKey }
  | { type: 'ttsSentences'; chapter: ChapterKey }
  | { type: 'ttsSpeaking'; chapter: ChapterKey; id: number }
  | { type: 'ttsState'; state: 'playing' | 'paused' | 'stopped' | 'error'; error?: string }
  | { type: 'ttsChapterEnd'; chapter: ChapterKey }
  | { type: 'ttsVoices'; voices: VoiceInfo[] }
  | { type: 'searchResult'; count: number; current: number; query: string }
  | {
      type: 'annotate';
      action: 'add' | 'update' | 'remove';
      id?: string | number;
      locator?: ReaderLocator;
      text?: string;
      color?: number;
      note?: string;
      chapter: ChapterKey;
    }
  | {
      type: 'bookmark';
      action: 'add' | 'remove';
      id?: string | number;
      locator?: ReaderLocator;
      text?: string;
      chapter: ChapterKey;
    }
  | { type: 'readAloudHere'; chapter: ChapterKey; id: number };

/** The reader's locator; a highlight's has the end point too. */
export interface ReaderLocator {
  chapter: ChapterKey;
  block: number;
  offset: number;
  progression: number;
  end?: { block: number; offset: number };
}

export interface FontFaceSpec {
  family: string;
  url: string;
  weight?: string;
  style?: string;
}

/**
 * The `settings` message for the user's prefs: every stored key (the reader clamps them again), `systemDark` for
 * Follow system (the app's appearance, not the web view's), the reading pace the host saved (`wpm`, 0 = none) and
 * the platform's reduced motion. `autoScroll` is the running speed: 0 while auto-scroll is paused.
 */
export function readerSettings(
  p: NovelPrefs,
  dark: boolean,
  reduceMotion: boolean,
  run: { wpm?: number; autoScroll?: number; kind?: 'book' | 'web' } = {},
): Record<string, unknown> {
  const { profiles: _profiles, ...stored } = p;
  return {
    ...stored,
    autoScroll: run.autoScroll ?? 0,
    reduceMotion,
    systemDark: dark,
    wpm: run.wpm ?? 0,
    kind: run.kind ?? 'web',
  };
}

const faces: Record<string, { family: string; file: string; weight?: string; style?: string }[]> = {
  newsreader: [
    { family: 'Newsreader', file: 'Newsreader.ttf', weight: '200 800' },
    { family: 'Newsreader', file: 'Newsreader-Italic.ttf', weight: '200 800', style: 'italic' },
  ],
  atkinson: [
    { family: 'Atkinson Hyperlegible', file: 'AtkinsonHyperlegible-Regular.ttf', weight: '400' },
    { family: 'Atkinson Hyperlegible', file: 'AtkinsonHyperlegible-Bold.ttf', weight: '700' },
    {
      family: 'Atkinson Hyperlegible',
      file: 'AtkinsonHyperlegible-Italic.ttf',
      weight: '400',
      style: 'italic',
    },
  ],
};

const dataCache = new Map<string, Promise<string>>();

async function dataUrl(file: string): Promise<string> {
  let p = dataCache.get(file);
  if (!p) {
    p = fetch(`/fonts/${file}`)
      .then((r) => r.blob())
      .then(
        (blob) =>
          new Promise<string>((resolve, reject) => {
            const fr = new FileReader();
            fr.onload = () => resolve(String(fr.result));
            fr.onerror = () => reject(fr.error);
            fr.readAsDataURL(blob);
          }),
      );
    dataCache.set(file, p);
  }
  return p;
}

/**
 * The bundled font files for a reading font, as `fontFaces`. The frame's CSP allows only its own scheme and `data:`
 * fonts, so inside the app the files (served from the app's `/fonts`) travel as data URLs; in the browser build the
 * reader shares our origin and loads `/fonts/…` itself. System fonts need none.
 */
export async function fontFacesFor(font: NovelPrefs['font'], customName = ''): Promise<FontFaceSpec[]> {
  if (font === 'custom') return customFontFaces(customName);
  const list = faces[font];
  if (!list) return [];
  try {
    return await Promise.all(
      list.map(async (f) => ({
        family: f.family,
        weight: f.weight,
        style: f.style,
        url: isTauri ? await dataUrl(f.file) : `/fonts/${f.file}`,
      })),
    );
  } catch {
    return [];
  }
}

let customUrl: Promise<string | null> | undefined;

/** The user's imported font as `fontFaces` (a data URL: the frame allows only its scheme and `data:` fonts). */
export async function customFontFaces(family: string): Promise<FontFaceSpec[]> {
  if (!family) return [];
  customUrl ??= novelsApi.fontUrl().catch(() => null);
  const url = await customUrl;
  return url ? [{ family, url, weight: '100 900' }] : [];
}

/** Forget the cached custom font (after an import or a removal). */
export function resetCustomFont() {
  customUrl = undefined;
  if (typeof window !== 'undefined') window.dispatchEvent(new Event('novel-font-changed'));
}

export { novelFonts };

/** The reader's page as one HTML string for the browser build (no `yorin-book://` there): CSS and JS inlined. */
export async function inlineReaderDoc(): Promise<string> {
  const [html, js, css] = await Promise.all([
    import('../../../../../shared/novel-reader/dist/reader.html?raw'),
    import('../../../../../shared/novel-reader/dist/novel-reader.js?raw'),
    import('../../../../../shared/novel-reader/dist/novel-reader.css?raw'),
  ]);
  return html.default
    .replace(/<link[^>]*novel-reader\.css[^>]*>/, () => `<style>${css.default}</style>`)
    .replace(
      /<script src="novel-reader\.js"><\/script>/,
      () => `<script>${js.default.replace(/<\/script/gi, '<\\/script')}</script>`,
    );
}

/**
 * One reader frame. Inside the app it talks `postMessage` to the `yorin-book://` page; in the browser build the frame
 * is a same-origin `srcdoc` and is driven through `window.novelReader` directly.
 */
export class ReaderFrame {
  #frame: HTMLIFrameElement;
  #listeners = new Set<(m: ReaderMessage) => void>();
  #cleanup: (() => void)[] = [];
  /** Set once the frame said `ready` (or loaded, inline). */
  ready: Promise<void>;

  constructor(frame: HTMLIFrameElement) {
    this.#frame = frame;
    let resolveReady!: () => void;
    this.ready = new Promise((r) => (resolveReady = r));
    if (isTauri) {
      const onMessage = (e: MessageEvent) => {
        if (e.source !== frame.contentWindow) return;
        const d = e.data as { source?: string; message?: ReaderMessage } | null;
        if (!d || d.source !== 'novel-reader' || !d.message) return;
        if (d.message.type === 'ready') resolveReady();
        this.#emit(d.message);
      };
      window.addEventListener('message', onMessage);
      this.#cleanup.push(() => window.removeEventListener('message', onMessage));
    } else {
      const onLoad = () => {
        const w = frame.contentWindow;
        if (!w) return;
        const on = (e: Event) => this.#emit((e as CustomEvent<ReaderMessage>).detail);
        w.addEventListener('novel-reader', on);
        // `ready` was posted while the script ran, before this listener existed.
        resolveReady();
        this.#emit({ type: 'ready' });
      };
      frame.addEventListener('load', onLoad);
      this.#cleanup.push(() => frame.removeEventListener('load', onLoad));
    }
  }

  #emit(m: ReaderMessage) {
    for (const l of this.#listeners) l(m);
  }

  on(listener: (m: ReaderMessage) => void): () => void {
    this.#listeners.add(listener);
    return () => this.#listeners.delete(listener);
  }

  /** Sends a host message (`open`, `settings`, `goto`, `next`, `prev`). */
  send(message: Record<string, unknown>) {
    const w = this.#frame.contentWindow as (Window & { novelReader?: { receive(m: unknown): void } }) | null;
    if (!w) return;
    if (isTauri) w.postMessage({ target: 'novel-reader', message }, '*');
    else w.novelReader?.receive(message);
  }

  destroy() {
    for (const c of this.#cleanup) c();
    this.#cleanup = [];
    this.#listeners.clear();
  }
}
