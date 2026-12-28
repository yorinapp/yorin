import { describe, expect, it } from 'vitest';
import {
  CHECK_INTERVAL,
  KEPT_OUTCOMES,
  ago,
  append,
  classify,
  errorSummary,
  isDue,
  isSeriesGone,
  networkAllows,
  pickSeries,
  shouldAlert,
  sortWorstFirst,
  statusOf,
  type HealthRecord,
  type Outcome,
} from './monitor';

const ok = (date: number): Outcome => ({ date, operation: 'healthCheck' });
const bad = (date: number, error: Outcome['error'] = 'network'): Outcome => ({
  date,
  operation: 'libraryUpdate',
  error,
});
const rec = (...o: Outcome[]): HealthRecord | undefined =>
  o.reduce<HealthRecord | undefined>((r, x) => append(r, x), undefined);
const DAY = 24 * 3600 * 1000;

describe('status', () => {
  it('no outcomes is unknown, successes healthy', () => {
    expect(statusOf(undefined)).toBe('unknown');
    expect(statusOf(rec(ok(1), ok(2)), 3)).toBe('healthy');
  });
  it('one failure degraded, two failing, a week dead', () => {
    expect(statusOf(rec(ok(1), bad(2)), 3)).toBe('degraded');
    expect(statusOf(rec(ok(1), bad(2), bad(3)), 4)).toBe('failing');
    expect(statusOf(rec(ok(1), bad(2), bad(3)), 2 + 8 * DAY)).toBe('dead');
  });
  it('a Cloudflare check on the last request wins', () => {
    expect(statusOf(rec(ok(1), bad(2, 'cloudflare')), 3)).toBe('needsCloudflare');
  });
  it('a third of the recent ones failing is degraded', () => {
    expect(statusOf(rec(bad(1), ok(2), ok(3)), 4)).toBe('degraded');
    expect(
      statusOf(rec(bad(1), ok(2), ok(3), ok(4), ok(5), ok(6), ok(7), ok(8), ok(9), ok(10), ok(11)), 12),
    ).toBe('healthy');
  });
  it('keeps 20 outcomes and the failing-since date', () => {
    const r = rec(...Array.from({ length: 30 }, (_, i) => bad(i + 1)))!;
    expect(r.outcomes).toHaveLength(KEPT_OUTCOMES);
    expect(r.failingSince).toBe(1);
    expect(append(r, ok(99)).failingSince).toBeNull();
  });
});

describe('rules', () => {
  it('classifies errors', () => {
    expect(classify({ kind: 'Challenge', message: {} })?.kind).toBe('cloudflare');
    expect(classify({ kind: 'Timeout', message: 'x' })?.kind).toBe('timeout');
    expect(classify(new Error('HTTP 503 from site'))).toMatchObject({ kind: 'http', code: 503 });
    expect(classify(new DOMException('x', 'AbortError'))).toBeNull();
  });
  it('summarises the last failure', () => {
    expect(errorSummary(rec(bad(1, 'timeout')))).toBe('Timed out · Library update');
    expect(errorSummary(rec(ok(1)))).toBeNull();
  });
  it('alerts on newly bad, dead or Cloudflare', () => {
    expect(shouldAlert('healthy', 'failing')).toBe(true);
    expect(shouldAlert('failing', 'failing')).toBe(false);
    expect(shouldAlert('failing', 'dead')).toBe(true);
    expect(shouldAlert('degraded', 'failing')).toBe(false);
    expect(shouldAlert('failing', 'healthy')).toBe(false);
  });
  it('is due once a day when on', () => {
    expect(isDue(false, null)).toBe(false);
    expect(isDue(true, null)).toBe(true);
    expect(isDue(true, 0, CHECK_INTERVAL - 10 * 60 * 1000)).toBe(true);
    expect(isDue(true, 0, CHECK_INTERVAL / 2)).toBe(false);
  });
  it('series take turns by id', () => {
    const s = [{ id: 9 }, { id: 3 }, { id: 5 }];
    expect([0, 1, 2, 3].map((t) => pickSeries(s, t)?.id)).toEqual([3, 5, 9, 3]);
    expect(pickSeries([], 0)).toBeNull();
  });
  it('never offline or on a metered connection', () => {
    expect(networkAllows({ onLine: true })).toBe(true);
    expect(networkAllows({ onLine: false })).toBe(false);
    expect(networkAllows({ onLine: true, connection: { type: 'cellular' } })).toBe(false);
    expect(networkAllows({ onLine: true, connection: { saveData: true } })).toBe(false);
  });
  it('sorts worst first then by name, and words the age', () => {
    const rows = [
      { name: 'B', record: rec(ok(1)) },
      { name: 'A', record: undefined },
      { name: 'C', record: rec(bad(1), bad(2)) },
    ];
    expect(sortWorstFirst(rows, 3).map((r) => r.name)).toEqual(['C', 'A', 'B']);
    expect(ago(0, 3 * DAY)).toBe('3 days ago');
  });
});

describe('health checks and real requests', () => {
  const check = (date: number, error?: Outcome['error']): Outcome => ({
    date,
    operation: 'healthCheck',
    error,
  });
  const real = (date: number, error?: Outcome['error']): Outcome => ({ date, operation: 'browse', error });

  it('a failed check before a working request no longer counts', () => {
    expect(statusOf(rec(check(1, 'http'), real(2)), 3)).toBe('healthy');
  });

  it('a failed check after a working request still counts', () => {
    expect(statusOf(rec(real(1), check(2, 'http')), 3)).toBe('degraded');
  });

  it('a failed real request is never discarded', () => {
    expect(statusOf(rec(real(1), real(2, 'http')), 3)).toBe('degraded');
  });

  it('404 and 410 say the series is gone', () => {
    expect(isSeriesGone(new Error('HTTP 404'))).toBe(true);
    expect(isSeriesGone(new Error('HTTP 410'))).toBe(true);
    expect(isSeriesGone(new Error('HTTP 500'))).toBe(false);
    expect(isSeriesGone(new Error('timed out'))).toBe(false);
  });
});
