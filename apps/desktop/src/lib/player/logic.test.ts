import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  autoSkipAt,
  classifyEngineError,
  decidePlayback,
  failoverOrder,
  hasExpiringCredentials,
  isMetadataOnly,
  isPermanent,
  resumeSource,
  startCapMs,
  startTimedOut,
  stallPolicy,
  classify,
  isEnding,
  isWatched,
  nextEpisode,
  nextInShow,
  pillSegment,
  ProgressThrottle,
  resumePosition,
  sanitize,
  shouldPersist,
  skipLabel,
  type Segment,
  type SkipType,
} from './logic';

/* eslint-disable @typescript-eslint/no-explicit-any */
const cases = JSON.parse(
  readFileSync(resolve(process.cwd(), '../../contracts/fixtures/logic-cases.json'), 'utf8'),
) as Record<string, any[]>;

const segments: Segment[] = cases.skipSegments!.map((s) => ({
  type: s.type as SkipType,
  startMs: s.startMs,
  endMs: s.endMs,
}));
const call = (c: any, fn: typeof autoSkipAt) =>
  fn(c.posMs, segments, { op: c.op, ed: c.ed, recap: c.recap }, new Set(c.fired), c.resumePending)?.startMs ??
  null;

describe('logic-cases.json (shared with iOS, Android and the core)', () => {
  it('classifies skip types', () => {
    for (const [raw, want] of cases.skipClassify!) expect(classify(raw), raw).toBe(want);
  });
  it('labels skip types', () => {
    for (const c of cases.skipLabels!) {
      expect(skipLabel(c.type)).toBe(c.label);
      expect(isEnding(c.type)).toBe(c.isEnding);
    }
  });
  it('auto-skips', () => {
    for (const c of cases.autoSkip!) expect(call(c, autoSkipAt), JSON.stringify(c)).toBe(c.expectStart);
  });
  it('shows the pill', () => {
    for (const c of cases.pill!) expect(call(c, pillSegment), JSON.stringify(c)).toBe(c.expectStart);
  });
  it('applies the watched rule', () => {
    for (const c of cases.watched!)
      expect(isWatched(c.posMs, c.durMs, c.edStartMs, c.threshold ?? undefined), JSON.stringify(c)).toBe(
        c.expect,
      );
  });
  it('guards persisted positions', () => {
    for (const c of cases.persist!)
      expect(shouldPersist(c.posMs, c.lastGoodMs, c.elapsedMs, c.durMs, c.userSeek), JSON.stringify(c)).toBe(
        c.expect,
      );
  });
  it('picks the resume position', () => {
    for (const c of cases.resume!) expect(resumePosition(c.savedMs, c.durMs, c.edStartMs)).toBe(c.expect);
  });
  it('finds the next episode', () => {
    for (const group of cases.nextEpisode!)
      for (const c of group.cases)
        expect(nextEpisode(c.current, group.episodes, c.skipFiller)?.id ?? null, JSON.stringify(c)).toBe(
          c.expect,
        );
  });
});

describe('extras', () => {
  it('maps the core names', () => {
    expect(classify('mixed-outro')).toBe('mixed-ed');
    expect(classify('mixed-intro')).toBe('mixed-op');
  });
  it('sanitizes segments', () => {
    expect(
      sanitize(
        [
          { type: 'ed', startMs: 900, endMs: 2000 },
          { type: 'op', startMs: -5, endMs: 100 },
          { type: 'recap', startMs: 1500, endMs: 1600 },
        ],
        1000,
      ),
    ).toEqual([
      { type: 'op', startMs: 0, endMs: 100 },
      { type: 'ed', startMs: 900, endMs: 1000 },
    ]);
  });
  it('throttles writes to 10 s', () => {
    const t = new ProgressThrottle();
    expect(t.due(10_000)).toBe(true);
    expect(t.due(15_000)).toBe(false);
    expect(t.due(20_000)).toBe(true);
  });
});

describe('up next across seasons', () => {
  // A Lost-like show, listed out of order like a provider might: S1 has 24 episodes, S2 has 3, S3 has 2, specials.
  const ep = (season: number, number: number) => ({ id: `S${season}E${number}`, season, number });
  const show = [
    ...[1, 2, 3].map((n) => ep(2, n)),
    ...[1, 2].map((n) => ep(0, n)),
    ...Array.from({ length: 24 }, (_, i) => ep(1, i + 1)),
    ...[1, 2].map((n) => ep(3, n)),
  ];
  const next = (id: string) => nextInShow(id, show);

  it('plays the next episode of the same season, not E1 of the next season', () => {
    expect(next('S1E1')).toBe('S1E2');
    expect(next('S1E23')).toBe('S1E24');
    expect(next('S2E1')).toBe('S2E2');
    expect(next('S3E1')).toBe('S3E2');
  });

  it('moves to the first episode of the next season after the last one', () => {
    expect(next('S1E24')).toBe('S2E1');
    expect(next('S2E3')).toBe('S3E1');
  });

  it('has nothing after the last episode of the last season', () => {
    expect(next('S3E2')).toBeNull();
  });

  it('never offers a special after a regular episode; specials follow each other, then S1·E1', () => {
    for (const e of show.filter((x) => x.season > 0)) expect(next(e.id) ?? '').not.toMatch(/^S0/);
    expect(next('S0E1')).toBe('S0E2');
    expect(next('S0E2')).toBe('S1E1');
  });

  it('skips episodes that cannot play', () => {
    const list = show.map((e) => ({ ...e, playable: e.id !== 'S1E2' }));
    expect(nextInShow('S1E1', list)).toBe('S1E3');
  });
});

describe('failover order', () => {
  const st = (id: string, providerId: string, rank: number, extra = {}) => ({
    id,
    providerId,
    rank,
    blocked: null,
    p2p: false,
    ...extra,
  });
  const alts = [st('x1', 'addon', 0), st('c2', 'cloud', 2), st('c1', 'cloud', 1), st('x2', 'addon', 3)];
  it("stays on the failed stream's provider first, best ranked first", () => {
    expect(failoverOrder({ providerId: 'cloud' }, alts, new Set()).map((a) => a.id)).toEqual([
      'c1',
      'c2',
      'x1',
      'x2',
    ]);
  });
  it('falls through to the other providers by rank when none is left', () => {
    expect(failoverOrder({ providerId: 'cloud' }, alts, new Set(['c1', 'c2'])).map((a) => a.id)).toEqual([
      'x1',
      'x2',
    ]);
  });
  it('skips blocked streams and, after a torrent, other torrents', () => {
    const list = [
      st('b', 'cloud', 1, { blocked: 'Needs a VPN' }),
      st('t', 'cloud', 2, { p2p: true }),
      st('h', 'cloud', 3),
    ];
    expect(failoverOrder({ providerId: 'cloud' }, list, new Set()).map((a) => a.id)).toEqual(['t', 'h']);
    expect(failoverOrder({ providerId: 'cloud' }, list, new Set(), true).map((a) => a.id)).toEqual(['h']);
  });
});

describe('playback policy (contracts/fixtures/playback/error-policy.json)', () => {
  const policy = JSON.parse(
    readFileSync(resolve(process.cwd(), '../../contracts/fixtures/playback/error-policy.json'), 'utf8'),
  ) as Record<string, any[]>;

  it('classifies permanent and transient failures', () => {
    for (const c of policy.classify!)
      expect(isPermanent(c.kind, c.status), JSON.stringify(c)).toBe(c.permanent);
  });
  it('knows signed links', () => {
    for (const c of policy.expiringCredentials!)
      expect(hasExpiringCredentials(c.url), c.url).toBe(c.expiring);
  });
  it('decides what to do with a failure', () => {
    for (const c of policy.decide!) {
      const d = decidePlayback(c.input);
      expect(d, c._case).toEqual(c.expect);
    }
  });
  it('watches a start by buffer growth and the cap', () => {
    for (const c of policy.watchdog!) {
      const cap = startCapMs(c.url, c.container, c.sizeBytes, c.height, c.remux);
      expect(cap, c._case).toBe(c.capMs);
      const failed = startTimedOut(c.elapsedMs, c.sinceBufferGrowthMs, cap);
      expect(failed ? 'fail' : 'wait', c._case).toBe(c.result);
    }
  });
  it('handles a stall during playback', () => {
    for (const c of policy.stall!) {
      const { stallsHandled, positionMs, bufferedEndMs } = c.input;
      const r = stallPolicy(stallsHandled, positionMs, bufferedEndMs);
      expect(r, c._case).toEqual({ action: c.expect.action, seekToMs: c.expect.seekToMs ?? null });
    }
  });
  it('reads an engine error text', () => {
    expect(classifyEngineError('HTTP error 403 Forbidden')).toEqual({ kind: 'http', status: 403 });
    expect(classifyEngineError('hls.js: manifestLoadError (response 404)')).toEqual({
      kind: 'http',
      status: 404,
    });
    expect(classifyEngineError('Connection timed out').kind).toBe('timeout');
    expect(classifyEngineError('Connection reset by peer').kind).toBe('reset');
    expect(classifyEngineError('Unrecognized file format').kind).toBe('unsupported');
    expect(classifyEngineError('loading failed')).toEqual({ kind: 'network', status: null });
    expect(classifyEngineError(null)).toEqual({ kind: 'network', status: null });
  });
});

describe('failover candidates (contracts/fixtures/playback/failover.json)', () => {
  const fx = JSON.parse(
    readFileSync(resolve(process.cwd(), '../../contracts/fixtures/playback/failover.json'), 'utf8'),
  ) as { candidates: any[]; cases: any[]; byKind: { candidates: any[]; cases: any[] } };
  const stream = (c: any, rank: number) => ({
    id: c.id,
    providerId: c.provider,
    rank,
    blocked: null,
    p2p: false,
    infoHash: c.infoHash,
    fileIdx: c.fileIdx,
    uncachedDebrid: !!c.uncachedDebrid,
    sourceKind: c.kind as 'extension' | 'addon' | 'torrent' | undefined,
  });
  it('orders the next streams', () => {
    const list = fx.candidates.map(stream);
    list.forEach((s, i) => (s.rank = i));
    for (const c of fx.cases) {
      const triedStreams = (c.tried as any[]).map((t) => stream(t, 0));
      const tried = new Set<string>([c.failed.id, ...triedStreams.map((t) => t.id)]);
      const order = failoverOrder(stream(c.failed, 0), list, tried, false, triedStreams).map((a) => a.id);
      expect(order, c._case).toEqual(c.order);
    }
  });
  it('sends other providers to extensions, then add-ons, then torrents', () => {
    const list = fx.byKind.candidates.map(stream);
    list.forEach((x, i) => (x.rank = i));
    for (const c of fx.byKind.cases) {
      const tried = new Set<string>([c.failed.id, ...(c.tried as string[])]);
      const order = failoverOrder(stream(c.failed, 0), list, tried).map((a) => a.id);
      expect(order, c._case).toEqual(c.order);
    }
  });
});

describe('resume source (contracts/fixtures/playback/resume-source.json)', () => {
  const fx = JSON.parse(
    readFileSync(resolve(process.cwd(), '../../contracts/fixtures/playback/resume-source.json'), 'utf8'),
  ) as { isMetadataOnly: any[]; decide: any[] };
  it('knows metadata-only names', () => {
    for (const c of fx.isMetadataOnly) expect(isMetadataOnly(c.name), c.name).toBe(c.metadataOnly);
  });
  it('picks the source a Continue plays from', () => {
    for (const c of fx.decide) {
      const want = c.action === 'playFrom' ? { action: 'playFrom', source: c.source } : { action: c.action };
      expect(resumeSource({ origin: c.origin, played: c.played, picked: c.picked }), c.name).toEqual(want);
    }
  });
});
