import { describe, expect, it } from 'vitest';
import { defaults, sanitize } from './schema';
import { layoutDefaults, moved, sanitizeItems, sanitizeLayout, shownIds, toggledItem } from './layout';
import portable from './portable.json';

describe('layout settings', () => {
  it('puts Recently added after Continue in a stored layout that lacks it', () => {
    const stored = [
      { id: 'hero', on: true },
      { id: 'continue', on: true },
      { id: 'trending', on: true },
    ];
    const rows = sanitizeLayout({ homeRows: stored }).homeRows;
    expect(rows.map((i) => i.id)).toEqual([
      'hero',
      'continue',
      'recent',
      'trending',
      'quickLinks',
      'airing',
      'because',
    ]);
    expect(rows.find((i) => i.id === 'recent')?.on).toBe(false);
    expect(shownIds(rows)).not.toContain('recent');
  });

  it('defaults to the look from before it was customisable', () => {
    expect(defaults.layout).toEqual(layoutDefaults);
    expect(shownIds(layoutDefaults.quickFilters)).toEqual(['unread', 'started', 'completed', 'bookmarked']);
    expect(shownIds(layoutDefaults.mangaPanels)).toEqual(['quickFilters', 'upNext']);
    expect(shownIds(layoutDefaults.homeRows)).toEqual([
      'hero',
      'quickLinks',
      'continue',
      'airing',
      'because',
      'trending',
    ]);
    expect(sanitize({}).layout).toEqual(layoutDefaults);
    expect(sanitize({ layout: 'nope' }).layout).toEqual(layoutDefaults);
  });

  it('keeps the stored order, drops unknown and repeated ids, appends missing ones', () => {
    const list = sanitizeItems(
      [
        { id: 'trending', on: false },
        { id: 'bogus', on: true },
        { id: 'continue', on: 'yes' },
        { id: 'trending', on: true },
        'junk',
      ],
      layoutDefaults.homeRows,
    );
    expect(list.map((i) => i.id)).toEqual([
      'trending',
      'continue',
      'hero',
      'quickLinks',
      'recent',
      'airing',
      'because',
    ]);
    expect(list[0]).toEqual({ id: 'trending', on: false });
    // A broken `on` falls back to the default.
    expect(list[1]).toEqual({ id: 'continue', on: true });
  });

  it('sanitises each list on its own', () => {
    const l = sanitizeLayout({ quickFilters: [{ id: 'tracked', on: true }], videoPanels: 3 });
    expect(l.quickFilters[0]).toEqual({ id: 'tracked', on: true });
    expect(l.quickFilters).toHaveLength(7);
    expect(l.videoPanels).toEqual(layoutDefaults.videoPanels);
  });

  it('moves and toggles', () => {
    expect(moved(['a', 'b', 'c'], 0, 2)).toEqual(['b', 'c', 'a']);
    expect(moved(['a', 'b', 'c'], 2, -5)).toEqual(['c', 'a', 'b']);
    expect(moved(['a', 'b'], 5, 0)).toEqual(['a', 'b']);
    expect(shownIds(toggledItem(layoutDefaults.mangaPanels, 'upNext', false))).toEqual(['quickFilters']);
  });
});

describe('what travels to backups and sync', () => {
  it('lists every setting exactly once as synced or local', () => {
    const all = [...portable.synced, ...portable.local].sort();
    expect(all).toEqual(Object.keys(defaults).sort());
    expect(new Set(all).size).toBe(all.length);
  });

  it('keeps device-only settings local', () => {
    for (const k of [
      'sidebarCollapsed',
      'mode',
      'onboarded',
      'seenRelease',
      'updateChannel',
      'librarySource',
    ]) {
      expect(portable.local).toContain(k);
    }
    expect(portable.synced).toContain('layout');
    expect(portable.localFields.player).toContain('audioOutput');
    expect(portable.localFields.library).toContain('category');
  });
});
