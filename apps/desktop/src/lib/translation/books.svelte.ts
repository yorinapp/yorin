import { failureText } from './format';
import { translationApi } from './index';
import { translation } from './store.svelte';
import type { BookEvent, Failure } from './types';

export type BookView = 'original' | 'translated' | 'both';

/** What the controller needs from the reader. */
export interface BookHost {
  /** Open the chapter again with this HTML (the translated one, or the original `null`), at the same place. */
  show(html: string | null): void;
  toast(t: { title: string; detail?: string; tone?: 'danger' | 'default' }): void;
}

/**
 * "Translate chapter" in the novel reader. The core translates the paragraphs at the reading position and a few
 * ahead first, then the rest; the reader shows the chapter as soon as the first part is ready and again when it is
 * whole. A failure keeps what was translated: the bar says "Translated up to paragraph N" with Retry, and the other
 * modes. Switching between Original, Translated and Side by side reuses the cache, so it is instant.
 */
export class BookTranslation {
  /** On for this reading session: the next chapter is translated as it opens. */
  active = $state(false);
  view = $state<BookView>('translated');
  phase = $state<'idle' | 'running' | 'failed' | 'done'>('idle');
  done = $state(0);
  total = $state(0);
  nextParagraph = $state(0);
  error = $state<Failure | null>(null);
  #job: string | null = null;
  #last: { chapterKey: string; html: string; progression: () => number } | null = null;
  #host: BookHost;
  #off: Promise<() => void> | null = null;

  constructor(host: BookHost) {
    this.#host = host;
  }

  get percent() {
    return this.total ? Math.round((this.done / this.total) * 100) : 0;
  }

  get upToLine() {
    return this.nextParagraph > 1
      ? `Translated up to paragraph ${this.nextParagraph - 1}`
      : 'Nothing translated yet';
  }

  listen() {
    this.#off ??= translationApi.onBook((e) => this.#event(e));
  }

  stop() {
    void this.#off?.then((f) => f());
    this.#off = null;
  }

  /** Start (or restart) translating the open chapter. `progression` is read when the job starts. */
  async start(
    chapter: { chapterKey: string; html: string; progression: () => number },
    view: BookView = this.view,
  ) {
    this.listen();
    await this.cancel();
    this.active = true;
    this.view = view;
    this.#last = chapter;
    this.phase = 'running';
    this.done = 0;
    this.total = 0;
    this.nextParagraph = 1;
    this.error = null;
    if (view === 'original') {
      this.#host.show(null);
      this.phase = 'idle';
      return;
    }
    const target = translation.target;
    try {
      this.#job = await translationApi.bookStart({
        chapterKey: chapter.chapterKey,
        html: chapter.html,
        source: translation.settings?.source || 'auto',
        target,
        progression: chapter.progression(),
        show: view === 'both' ? 'both' : 'translated',
      });
    } catch (e) {
      this.#fail({ code: 'other', message: e instanceof Error ? e.message : String(e) });
    }
  }

  /** Original, Translated or Side by side. */
  async setView(view: BookView) {
    if (!this.#last) return;
    if (view === 'original') {
      await this.cancel();
      this.view = view;
      this.phase = 'idle';
      this.#host.show(null);
      return;
    }
    await this.start(this.#last, view);
  }

  async retry() {
    if (this.#last) await this.start(this.#last);
  }

  async cancel() {
    if (this.#job && this.phase === 'running') await translationApi.bookCancel(this.#job);
    this.#job = null;
    if (this.phase === 'running') this.phase = 'idle';
  }

  /** Back to the original and off. */
  async off() {
    await this.cancel();
    const wasShowing = this.view !== 'original';
    this.active = false;
    this.phase = 'idle';
    this.error = null;
    this.#last = null;
    if (wasShowing) this.#host.show(null);
  }

  /** A chapter other than the translated one opened. */
  reset() {
    void this.cancel();
    this.#last = null;
    this.phase = 'idle';
    this.error = null;
  }

  #fail(f: Failure) {
    this.phase = 'failed';
    this.error = f;
  }

  #event(e: BookEvent) {
    if (this.#job === null && e.chapterKey === this.#last?.chapterKey) this.#job = e.jobId;
    if (e.jobId !== this.#job) return;
    this.done = e.done || this.done;
    this.total = e.total || this.total;
    this.nextParagraph = e.nextParagraph;
    switch (e.state) {
      case 'ready':
        if (e.html) this.#host.show(e.html);
        break;
      case 'done':
        this.phase = 'done';
        if (e.html) this.#host.show(e.html);
        break;
      case 'failed': {
        const f = e.error ?? { code: 'other', message: 'The translation stopped.' };
        if (e.html) this.#host.show(e.html);
        this.#fail(f);
        this.#host.toast({
          title: 'Chapter translation stopped',
          detail: failureText(f.code, f.message),
          tone: 'danger',
        });
        break;
      }
      case 'cancelled':
        this.phase = 'idle';
        break;
    }
  }
}
