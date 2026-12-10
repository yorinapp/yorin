import { describe, expect, it } from 'vitest';
import { orderNovelRows, type NovelSourceRow } from './novelRows';

const hit = (key: string) => ({
  type: 'novel' as const,
  key,
  title: key,
  thumb: null,
  caption: null,
  href: '/',
  inLibrary: false,
});
const row = (
  sourceId: string,
  state: NovelSourceRow['state'],
  at: number,
  hits: string[] = [],
): NovelSourceRow => ({
  sourceId,
  name: sourceId.toUpperCase(),
  state,
  hits: hits.map(hit),
  check: state === 'check' ? { host: 'novels.example', url: 'https://novels.example/' } : null,
  error: state === 'error' ? 'timeout' : null,
  at,
});

describe('orderNovelRows', () => {
  it('puts sources with results first in arrival order, then checks, failures and the empty ones', () => {
    const v = orderNovelRows([
      row('a', 'done', 1),
      row('b', 'check', 2),
      row('c', 'done', 4, ['x']),
      row('d', 'error', 3),
      row('e', 'done', 3, ['y']),
      row('f', 'loading', 0),
    ]);
    expect(v.results.map((r) => r.sourceId)).toEqual(['e', 'c']);
    expect(v.checks.map((r) => r.sourceId)).toEqual(['b']);
    expect(v.failed.map((r) => r.sourceId)).toEqual(['d']);
    expect(v.empty.map((r) => r.sourceId)).toEqual(['a']);
  });

  it('a retried source moves to where it arrives now', () => {
    const v = orderNovelRows([row('a', 'done', 5, ['x']), row('b', 'done', 2, ['y'])]);
    expect(v.results.map((r) => r.sourceId)).toEqual(['b', 'a']);
  });
});
