import { describe, expect, it } from 'vitest';
import type { NovelFilterDef } from './api';
import { activeCount, currentValue, cycleX, toggleIn, withValue } from './filters';

const defs: Record<string, NovelFilterDef> = {
  sort: {
    type: 'Picker',
    label: 'Sort',
    value: 'popular',
    options: [
      { label: 'Popular', value: 'popular' },
      { label: 'New', value: 'new' },
    ],
  },
  done: { type: 'Switch', label: 'Completed', value: false },
};

describe('novel filters', () => {
  it('keeps only what differs from the defaults', () => {
    let v = withValue(defs, {}, 'sort', 'new');
    expect(v).toEqual({ sort: { type: 'Picker', value: 'new' } });
    expect(currentValue(defs.sort!, v, 'sort')).toBe('new');
    expect(currentValue(defs.done!, v, 'done')).toBe(false);
    expect(activeCount(v)).toBe(1);
    v = withValue(defs, v, 'sort', 'popular');
    expect(v).toEqual({});
    expect(withValue(defs, {}, 'nope', 1)).toEqual({});
  });
  it('cycles tri-state and multi options', () => {
    let x = cycleX(undefined, 'a');
    expect(x).toEqual({ include: ['a'], exclude: [] });
    x = cycleX(x, 'a');
    expect(x).toEqual({ include: [], exclude: ['a'] });
    x = cycleX(x, 'a');
    expect(x).toEqual({ include: [], exclude: [] });
    expect(toggleIn(['a'], 'b')).toEqual(['a', 'b']);
    expect(toggleIn(['a', 'b'], 'a')).toEqual(['b']);
  });
});
