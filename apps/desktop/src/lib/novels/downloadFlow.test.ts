import { describe, expect, it } from 'vitest';
import {
  createDownloadFlow,
  phaseText,
  type CheckTarget,
  type FlowDeps,
  type FlowStep,
} from './downloadFlow';

const CHECK: CheckTarget = { host: 'files.example', url: 'https://files.example/dl/new' };

class Boom extends Error {
  constructor(
    message: string,
    public challenge: CheckTarget | null = null,
    public cancelled = false,
  ) {
    super(message);
  }
}

/** A flow whose runs answer from a script (a value, or an error), and whose checks answer from lists. */
function setup(runs: Array<string | Boom | (() => Promise<string>)>, hidden: boolean[], visible: boolean[]) {
  const log: string[] = [];
  const steps: FlowStep[] = [];
  const traces: string[] = [];
  let live = 0;
  let maxLive = 0;
  const deps: FlowDeps<string> = {
    async run() {
      live += 1;
      maxLive = Math.max(maxLive, live);
      log.push('run');
      try {
        const next = runs.shift();
        if (typeof next === 'function') return await next();
        await Promise.resolve();
        if (next instanceof Boom) throw next;
        return next ?? 'book';
      } finally {
        live -= 1;
      }
    },
    async hiddenCheck(url) {
      log.push(`hidden ${url}`);
      return hidden.shift() ?? false;
    },
    async visibleCheck(url) {
      log.push(`visible ${url}`);
      return visible.shift() ?? false;
    },
    describe: (e) => ({
      text: (e as Boom).message,
      challenge: (e as Boom).challenge ?? null,
      cancelled: !!(e as Boom).cancelled,
    }),
    onStep: (s) => steps.push(s),
    trace: (e, ok) => traces.push(ok === undefined ? e : `${e}:${ok}`),
  };
  return { deps, log, steps, traces, maxLive: () => maxLive };
}

describe('download flow', () => {
  it('a download without a check is one run', async () => {
    const t = setup(['book'], [], []);
    const flow = createDownloadFlow(t.deps);
    expect(await flow.run()).toEqual({ kind: 'done', value: 'book' });
    expect(t.log).toEqual(['run']);
    expect(flow.runs).toBe(1);
  });

  it('a check the hidden confirmation passes: exactly one restart, then the download', async () => {
    const t = setup([new Boom('check', CHECK), 'book'], [true], []);
    const flow = createDownloadFlow(t.deps);
    expect(await flow.run()).toEqual({ kind: 'done', value: 'book' });
    expect(t.log).toEqual(['run', `hidden ${CHECK.url}`, 'run']);
    expect(t.steps).toEqual(['running', 'checking', 'restarting']);
    expect(t.maxLive()).toBe(1);
  });

  it('a check the hidden confirmation cannot pass opens the visible one at the failed address, then restarts once', async () => {
    const t = setup([new Boom('check', CHECK), 'book'], [false], [true]);
    const flow = createDownloadFlow(t.deps);
    expect(await flow.run()).toEqual({ kind: 'done', value: 'book' });
    expect(t.log).toEqual(['run', `hidden ${CHECK.url}`, `visible ${CHECK.url}`, 'run']);
    expect(t.log.filter((l) => l === 'run')).toHaveLength(2);
    expect(t.steps).toEqual(['running', 'checking', 'confirming', 'restarting']);
    expect(t.traces).toEqual([
      'hidden-check-started',
      'hidden-check-failed',
      'visible-check-opened',
      'visible-check-closed:true',
      'restart',
    ]);
  });

  it('the restart is challenged too: at most one visible window per attempt, then a failure with Retry', async () => {
    const t = setup([new Boom('check', CHECK), new Boom('check again', CHECK), 'never'], [false], [true]);
    const flow = createDownloadFlow(t.deps);
    expect(await flow.run()).toEqual({ kind: 'failed', text: 'check again', challenge: CHECK });
    // hidden once, visible once, two runs, and no loop.
    expect(t.log).toEqual(['run', `hidden ${CHECK.url}`, `visible ${CHECK.url}`, 'run']);
  });

  it('a hidden pass whose restart is challenged gets the visible window once, then stops', async () => {
    const t = setup(
      [new Boom('c1', CHECK), new Boom('c2', CHECK), new Boom('c3', CHECK), 'never'],
      [true],
      [true],
    );
    const flow = createDownloadFlow(t.deps);
    const out = await flow.run();
    expect(out).toEqual({ kind: 'failed', text: 'c3', challenge: CHECK });
    expect(flow.runs).toBe(3);
    expect(t.log.filter((l) => l.startsWith('visible'))).toHaveLength(1);
    expect(t.log.filter((l) => l.startsWith('hidden'))).toHaveLength(1);
  });

  it('a visible window closed without a pass stops the attempt with the check as the failure', async () => {
    const t = setup([new Boom('check', CHECK), 'never'], [false], [false]);
    const flow = createDownloadFlow(t.deps);
    expect(await flow.run()).toEqual({ kind: 'failed', text: 'check', challenge: CHECK });
    expect(t.log).toEqual(['run', `hidden ${CHECK.url}`, `visible ${CHECK.url}`]);
  });

  it('a failure that is no check is the row failure at once', async () => {
    const t = setup([new Boom('example.test answered with HTTP 404.')], [], []);
    const flow = createDownloadFlow(t.deps);
    expect(await flow.run()).toEqual({
      kind: 'failed',
      text: 'example.test answered with HTTP 404.',
      challenge: null,
    });
    expect(t.log).toEqual(['run']);
  });

  it('the core reporting a cancel ends the attempt', async () => {
    const t = setup([new Boom('Download cancelled.', null, true)], [], []);
    expect(await createDownloadFlow(t.deps).run()).toEqual({ kind: 'cancelled' });
  });

  it('cancel while the confirmation waits: no restart, no visible window', async () => {
    let release: (v: boolean) => void = () => {};
    const t = setup([new Boom('check', CHECK), 'never'], [], [true]);
    t.deps.hiddenCheck = (url) => {
      t.log.push(`hidden ${url}`);
      return new Promise((resolve) => (release = resolve));
    };
    const flow = createDownloadFlow(t.deps);
    const pending = flow.run();
    await Promise.resolve();
    await Promise.resolve();
    flow.cancel();
    release(true);
    expect(await pending).toEqual({ kind: 'cancelled' });
    expect(t.log).toEqual(['run', `hidden ${CHECK.url}`]);
  });

  it('cancel during the visible window: the confirmation is ignored', async () => {
    let release: (v: boolean) => void = () => {};
    const t = setup([new Boom('check', CHECK), 'never'], [false], []);
    t.deps.visibleCheck = (url) => {
      t.log.push(`visible ${url}`);
      return new Promise((resolve) => (release = resolve));
    };
    const flow = createDownloadFlow(t.deps);
    const pending = flow.run();
    for (let i = 0; i < 6; i++) await Promise.resolve();
    flow.cancel();
    release(true);
    expect(await pending).toEqual({ kind: 'cancelled' });
    expect(t.log.filter((l) => l === 'run')).toHaveLength(1);
  });

  it('cancel during the run: even a late success is not reported as done', async () => {
    let finish: (v: string) => void = () => {};
    const t = setup([() => new Promise<string>((resolve) => (finish = resolve))], [], []);
    const flow = createDownloadFlow(t.deps);
    const pending = flow.run();
    flow.cancel();
    finish('book');
    expect(await pending).toEqual({ kind: 'cancelled' });
  });

  it('one flow never runs twice at the same time', async () => {
    const t = setup([() => new Promise<string>(() => {})], [], []);
    const flow = createDownloadFlow(t.deps);
    void flow.run();
    await expect(flow.run()).rejects.toThrow('already running');
  });
});

describe('phase text', () => {
  it('shows the plugin message with its countdown, else the phase', () => {
    expect(
      phaseText({ phase: 'waiting', message: 'Waiting for the download link', remainingSeconds: 12 }),
    ).toBe('Waiting for the download link — 12s');
    expect(phaseText({ phase: 'waiting', remainingSeconds: 3 })).toBe('Waiting for the download link — 3s');
    expect(phaseText({ phase: 'resolving' })).toBe('Getting the download link');
    expect(phaseText({ phase: 'waiting', remainingSeconds: 0 })).toBe('Waiting for the download link — 0s');
    expect(phaseText({})).toBe('Preparing the download');
    expect(phaseText({ phase: 'waiting', remainingSeconds: 400 })).toBe(
      'Waiting for the download link — 60s',
    );
  });
});
