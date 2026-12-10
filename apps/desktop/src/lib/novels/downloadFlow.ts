/**
 * One user attempt at "Download" for a book file, from the press to the finished book or a per-row failure.
 *
 * The core does the work (resolve the file, native download); this module only decides what happens when the core
 * reports a browser check, so the row survives it:
 *
 *   run -> [challenge at URL] -> hidden check (once per attempt) -> visible check at URL (once per attempt)
 *       -> the same download restarts -> ... -> done
 *
 * At most one hidden and one visible confirmation per attempt, so at most two automatic restarts; a restart that is
 * challenged after both were used stops with a failure the row shows with Retry. A confirmation that fails or is
 * closed without a pass stops the attempt. Cancel ends the attempt wherever it waits: no restart follows. There is
 * never more than one run at a time, and the flow never returns "nothing": every attempt ends in `done`, `failed` or
 * `cancelled`.
 *
 * Pure: no UI, no IPC. The sheet injects the effects.
 */

export interface CheckTarget {
  host: string;
  url: string;
}

/** What the sheet shows while the attempt waits (the core's own progress shows through while a run is going). */
export type FlowStep = 'running' | 'checking' | 'confirming' | 'restarting';

export interface FlowDeps<T> {
  /** The download itself (resolve + native download); rejects with the core's error. */
  run(): Promise<T>;
  /** Hidden browser confirmation at the failed URL: true when it passed. Never throws (a failure is false). */
  hiddenCheck(url: string): Promise<boolean>;
  /** The visible confirmation window at the failed URL: true when the user confirmed and cookies came back. */
  visibleCheck(url: string): Promise<boolean>;
  /** Reads a core error: its text, the check it asks for, whether it is the user's cancel. */
  describe(error: unknown): { text: string; challenge: CheckTarget | null; cancelled: boolean };
  onStep?(step: FlowStep): void;
  /** Diagnostics only (the opt-in trace); never carries addresses. */
  trace?(event: string, ok?: boolean): void;
}

export type FlowOutcome<T> =
  | { kind: 'done'; value: T }
  | { kind: 'failed'; text: string; challenge: CheckTarget | null }
  | { kind: 'cancelled' };

export interface DownloadFlow<T> {
  run(): Promise<FlowOutcome<T>>;
  /** The user's Cancel: the attempt ends, nothing restarts. The caller also cancels the core's run. */
  cancel(): void;
  /** Runs started so far (1 + automatic restarts). */
  readonly runs: number;
}

/** Hidden confirmations and visible windows an attempt may use. */
export const MAX_HIDDEN = 1;
export const MAX_VISIBLE = 1;

export function createDownloadFlow<T>(deps: FlowDeps<T>): DownloadFlow<T> {
  let cancelled = false;
  let runs = 0;
  let running = false;
  const step = (s: FlowStep) => deps.onStep?.(s);

  async function attempt(): Promise<FlowOutcome<T>> {
    let hidden = 0;
    let visible = 0;
    for (;;) {
      if (cancelled) return { kind: 'cancelled' };
      step(runs === 0 ? 'running' : 'restarting');
      runs += 1;
      let error: unknown;
      try {
        const value = await deps.run();
        return cancelled ? { kind: 'cancelled' } : { kind: 'done', value };
      } catch (e) {
        error = e;
      }
      const info = deps.describe(error);
      if (cancelled || info.cancelled) return { kind: 'cancelled' };
      const target = info.challenge;
      if (!target) return { kind: 'failed', text: info.text, challenge: null };

      // A browser check: keep the row, confirm at the address that showed it, then run the same download again.
      let confirmed = false;
      if (hidden < MAX_HIDDEN) {
        hidden += 1;
        step('checking');
        deps.trace?.('hidden-check-started');
        confirmed = await deps.hiddenCheck(target.url);
        deps.trace?.(confirmed ? 'hidden-check-passed' : 'hidden-check-failed');
        if (cancelled) return { kind: 'cancelled' };
      }
      if (!confirmed && visible < MAX_VISIBLE) {
        visible += 1;
        step('confirming');
        deps.trace?.('visible-check-opened');
        confirmed = await deps.visibleCheck(target.url);
        deps.trace?.('visible-check-closed', confirmed);
        if (cancelled) return { kind: 'cancelled' };
      }
      if (!confirmed) {
        deps.trace?.('restart-skipped', false);
        return { kind: 'failed', text: info.text, challenge: target };
      }
      deps.trace?.('restart');
    }
  }

  return {
    async run() {
      if (running) throw new Error('A download attempt is already running.');
      running = true;
      try {
        return await attempt();
      } finally {
        running = false;
      }
    },
    cancel() {
      cancelled = true;
    },
    get runs() {
      return runs;
    },
  };
}

/** What the row says while a resolve is going (phase, the plugin's message, its countdown). */
export interface ResolvePhase {
  phase?: string | null;
  message?: string | null;
  remainingSeconds?: number | null;
}

const PHASE_TEXT: Record<string, string> = {
  preparing: 'Preparing the download',
  checking: 'Checking the source',
  waiting: 'Waiting for the download link',
  resolving: 'Getting the download link',
  downloading: 'Downloading',
};

/** "Waiting for the download link — 12s"; the plugin's message wins over the phase's default. */
export function phaseText(p: ResolvePhase): string {
  const base = (p.message && p.message.trim()) || PHASE_TEXT[p.phase ?? ''] || PHASE_TEXT.preparing!;
  const left = p.remainingSeconds;
  return typeof left === 'number' && Number.isFinite(left) && left >= 0
    ? `${base} — ${Math.min(60, Math.round(left))}s`
    : base;
}

/** The row's second line for a step of the flow that is not the core's own progress. */
export const STEP_TEXT: Record<Exclude<FlowStep, 'running'>, string> = {
  checking: 'Checking the site…',
  confirming: 'Confirm the check in the browser window',
  restarting: 'Retrying the download…',
};
