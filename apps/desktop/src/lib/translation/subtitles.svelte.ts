import { clock, failureText } from './format';
import { translationApi } from './index';
import { translation } from './store.svelte';
import type { Failure, SubtitleCandidate, SubtitleEvent, SubtitleOptionLike } from './types';

/** What the controller needs from the playing session. */
export interface SubtitleHost {
  sessionId(): string | undefined;
  /** Seconds into the video. */
  position(): number;
  /** Adds a translated track to the player: `select` it now, `replace` the earlier version of the same name. */
  apply(option: SubtitleOptionLike, how: { select: boolean; replace: boolean }): Promise<void>;
  toast(t: { title: string; detail?: string; tone?: 'danger' | 'default' }): void;
}

/**
 * "Translate…" in the subtitle menu: one job at a time. The core translates the subtitle cue by cue from the
 * playing position and tells when the first minutes are ready (the track is added and selected), when more is
 * done, and when the file is complete (the track is swapped for the finished one). A failure keeps what was
 * translated and the banner says where it stopped, with Retry; it is never shown as complete.
 */
export class SubtitleTranslation {
  phase = $state<'idle' | 'running' | 'failed' | 'done'>('idle');
  done = $state(0);
  total = $state(0);
  upTo = $state(0);
  error = $state<Failure | null>(null);
  /** The track's name, "English (translated)". */
  label = $state('');
  #job: string | null = null;
  #last: { source: string; target: string; candidate: SubtitleCandidate } | null = null;
  #host: SubtitleHost;
  #off: Promise<() => void> | null = null;

  constructor(host: SubtitleHost) {
    this.#host = host;
  }

  /** Percent done, 0–100. */
  get percent() {
    return this.total ? Math.round((this.done / this.total) * 100) : 0;
  }

  /** "Translated up to 12:40". */
  get upToLine() {
    return `Translated up to ${clock(this.upTo)}`;
  }

  listen() {
    this.#off ??= translationApi.onSubtitle((e) => void this.#event(e));
  }

  stop() {
    void this.#off?.then((f) => f());
    this.#off = null;
  }

  async start(args: { source: string; target: string; candidate: SubtitleCandidate }) {
    const sessionId = this.#host.sessionId();
    if (!sessionId) return;
    this.listen();
    await this.cancel();
    this.#last = args;
    this.phase = 'running';
    this.done = 0;
    this.total = 0;
    this.upTo = this.#host.position();
    this.error = null;
    this.label = `${translation.name(args.target)} (translated)`;
    try {
      this.#job = await translationApi.subtitleStart({
        sessionId,
        sourceUrl: args.candidate.url,
        sourceName: args.candidate.name,
        source: args.source,
        target: args.target,
        startSeconds: this.#host.position(),
      });
    } catch (e) {
      this.#fail({ code: 'other', message: e instanceof Error ? e.message : String(e) });
    }
  }

  async retry() {
    if (this.#last) await this.start(this.#last);
  }

  async cancel() {
    if (this.#job && this.phase === 'running') await translationApi.subtitleCancel(this.#job);
    this.#job = null;
    if (this.phase === 'running') this.phase = 'idle';
  }

  dismiss() {
    this.phase = 'idle';
    this.error = null;
  }

  #fail(f: Failure) {
    this.phase = 'failed';
    this.error = f;
    this.#host.toast({
      title: 'Subtitle translation stopped',
      detail: failureText(f.code, f.message),
      tone: 'danger',
    });
  }

  async #event(e: SubtitleEvent) {
    if (this.#job === null) this.#job = e.jobId; // events can beat the command's answer
    if (e.jobId !== this.#job) return;
    this.done = e.done || this.done;
    this.total = e.total || this.total;
    if (e.upTo) this.upTo = e.upTo;
    switch (e.state) {
      case 'ready':
        if (e.option)
          await this.#host.apply(e.option, {
            select: translation.settings?.subtitlesSelectWhenReady ?? true,
            replace: false,
          });
        break;
      case 'done':
        this.phase = 'done';
        if (e.option) await this.#host.apply(e.option, { select: false, replace: true });
        this.#host.toast({ title: 'Subtitles translated', detail: this.label });
        setTimeout(() => this.phase === 'done' && this.dismiss(), 4000);
        break;
      case 'failed':
        this.#fail(e.error ?? { code: 'other', message: 'The translation stopped.' });
        break;
      case 'cancelled':
        this.phase = 'idle';
        break;
    }
  }
}
