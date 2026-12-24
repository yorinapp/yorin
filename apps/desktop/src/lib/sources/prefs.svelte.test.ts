import { beforeEach, describe, expect, it } from 'vitest';
import { forBrowse, migratePinKey, searchableSources, sourcePrefs, withSynced } from './prefs.svelte';

describe('source prefs', () => {
  beforeEach(() => {
    localStorage.clear();
    sourcePrefs.pinned = [];
    sourcePrefs.hidden = [];
    sourcePrefs.lastUsed = null;
  });
  it('pins and unpins, and keeps them', () => {
    sourcePrefs.toggle('/sources/a');
    sourcePrefs.toggle('/sources/b');
    expect(sourcePrefs.isPinned('/sources/a')).toBe(true);
    sourcePrefs.toggle('/sources/a');
    expect(sourcePrefs.pinned).toEqual(['/sources/b']);
    expect(JSON.parse(localStorage.getItem('yorin.sources.pinned')!)).toEqual(['/sources/b']);
  });
  it('pins and hides every key of a row, and unpins an old address with it', () => {
    sourcePrefs.pinned = ['/sources/addon/x'];
    sourcePrefs.setPinned(['1', '2'], true);
    expect(sourcePrefs.allPinned(['1', '2'])).toBe(true);
    sourcePrefs.setPinned(['x'], false, ['/sources/addon/x']);
    expect(sourcePrefs.pinned).toEqual(['1', '2']);
    sourcePrefs.setHidden(['7'], true);
    expect(sourcePrefs.isHidden('7')).toBe(true);
    expect(JSON.parse(localStorage.getItem('yorin.sources.hidden')!)).toEqual(['7']);
    sourcePrefs.setHidden(['7'], false);
    expect(sourcePrefs.hidden).toEqual([]);
  });
  it('lists for Browse without hidden ones, pinned first', () => {
    sourcePrefs.pinned = ['c'];
    sourcePrefs.hidden = ['b'];
    expect(forBrowse(['a', 'b', 'c'], (x) => x)).toEqual(['c', 'a']);
  });
  it('takes the account’s IDs and keeps device-only keys', () => {
    sourcePrefs.pinned = ['5', 'addon-key', '6'];
    sourcePrefs.adopt({ pinned: ['6', '9'], hidden: ['3'] });
    expect(sourcePrefs.pinned).toEqual(['6', '9', 'addon-key']);
    expect(sourcePrefs.hidden).toEqual(['3']);
    expect(sourcePrefs.synced()).toEqual({ pinned: ['6', '9'], hidden: ['3'] });
    expect(withSynced(['a'], [])).toEqual(['a']);
  });
  it('reads pins saved as browse addresses as source IDs', () => {
    expect(migratePinKey('/sources/-42')).toBe('-42');
    expect(migratePinKey('/sources/novel/17')).toBe('17');
    expect(migratePinKey('/sources/addon/x')).toBe('/sources/addon/x');
  });
  it('remembers the last source used', () => {
    sourcePrefs.use('/sources/a');
    sourcePrefs.use('/sources/b');
    expect(sourcePrefs.lastUsed).toBe('/sources/b');
    expect(localStorage.getItem('yorin.sources.lastUsed')).toBe('"/sources/b"');
  });
});

describe('searchableSources', () => {
  const list = [{ id: '1' }, { id: '2' }, { id: '3' }];
  it('asks every source unless only pinned', () => {
    expect(searchableSources(list, ['/sources/2'], false)).toHaveLength(3);
    expect(searchableSources(list, ['/sources/2', '/sources/9'], true)).toEqual([{ id: '2' }]);
    expect(searchableSources(list, [], true)).toEqual([]);
  });
});
