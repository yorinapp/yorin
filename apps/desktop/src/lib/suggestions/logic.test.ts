import { describe, expect, it } from 'vitest';
import { sanitizeSuggestionsPrefs, suggestionsDefaults, visibleRows } from './prefs';
import {
  appendNew,
  failureNote,
  groupRecommended,
  marks,
  recommendedPhase,
  seeAllHref,
  confidentMatch,
} from './logic';
import type { RecommendedItem } from './types';

const rec = (title: string, providers: RecommendedItem['providers']): RecommendedItem => ({
  title,
  cover: null,
  providers,
  links: [],
  inLibrary: false,
});

describe('suggestions prefs', () => {
  it('are on by default and expanded', () => {
    expect(suggestionsDefaults).toEqual({
      enabled: true,
      fromSource: true,
      recommended: true,
      collapsed: false,
    });
  });
  it('keeps valid switches and repairs the rest', () => {
    expect(sanitizeSuggestionsPrefs({ enabled: false, fromSource: 'no', collapsed: true })).toEqual({
      enabled: false,
      fromSource: true,
      recommended: true,
      collapsed: true,
    });
    expect(sanitizeSuggestionsPrefs(null)).toEqual(suggestionsDefaults);
  });
  it('hides a row that is off, and the whole section with the main switch', () => {
    const p = suggestionsDefaults;
    expect(visibleRows(p, true)).toEqual({ source: true, recommended: true });
    expect(visibleRows({ ...p, fromSource: false }, true)).toEqual({ source: false, recommended: true });
    expect(visibleRows(p, false)).toEqual({ source: false, recommended: true });
    expect(visibleRows({ ...p, enabled: false }, true)).toEqual({ source: false, recommended: false });
  });
});

describe('suggestions logic', () => {
  it('writes the provider marks in the fixed order', () => {
    expect(marks(['myanimelist', 'anilist'])).toBe('AL · MAL');
    expect(marks(['mangaupdates'])).toBe('MU');
  });
  it('names the providers that did not answer', () => {
    expect(failureNote([])).toBe('');
    expect(failureNote(['MangaUpdates'])).toBe("MangaUpdates didn't answer");
    expect(failureNote(['AniList', 'MyAnimeList'])).toBe("AniList and MyAnimeList didn't answer");
  });
  it('groups See all into best matches and one group per provider', () => {
    const g = groupRecommended([
      rec('A', ['anilist', 'myanimelist']),
      rec('B', ['mangaupdates']),
      rec('C', ['anilist']),
    ]);
    expect(g.best.map((i) => i.title)).toEqual(['A']);
    expect(g.byProvider.map((x) => [x.provider, x.items.map((i) => i.title)])).toEqual([
      ['anilist', ['A', 'C']],
      ['mangaupdates', ['B']],
      ['myanimelist', ['A']],
    ]);
  });
  it('reads empty and failed differently', () => {
    expect(recommendedPhase([], [])).toBe('empty');
    expect(recommendedPhase([], ['AniList'])).toBe('failed');
    expect(recommendedPhase([rec('A', ['anilist'])], ['AniList'])).toBe('ready');
  });
  it('opens See all on the row it came from', () => {
    const href = seeAllHref({
      row: 'source',
      kind: 'manga',
      title: 'Lantern & Atelier',
      mangaId: 7,
      source: { id: '12', name: 'Example Source' },
      altTitles: ['Atelier'],
    });
    expect(href).toBe(
      '/suggestions?row=source&kind=manga&title=Lantern%20%26%20Atelier&manga=7&source=12%7CExample%20Source&alt=Atelier',
    );
    const q = new URL(href, 'http://x').searchParams;
    expect([q.get('row'), q.get('manga'), q.get('source')]).toEqual(['source', '7', '12|Example Source']);
  });
  it('adds only on a single confident match', () => {
    const r = (title: string) => ({ title });
    expect(confidentMatch("The Lantern's Keeper!", [r('the lanterns keeper'), r('Other')])?.title).toBe(
      'the lanterns keeper',
    );
    expect(confidentMatch('Lantern', [r('Lantern'), r('lantern')])).toBeNull();
    expect(confidentMatch('Lantern', [r('Lantern Atelier')])).toBeNull();
    expect(confidentMatch('', [r('')])).toBeNull();
  });
});

describe('appendNew', () => {
  it('keeps what is on screen in place and adds new titles after it', () => {
    const shown = [
      { id: 1, inLibrary: false },
      { id: 2, inLibrary: false },
    ];
    const next = [
      { id: 3, inLibrary: false },
      { id: 2, inLibrary: true },
      { id: 1, inLibrary: false },
    ];
    expect(appendNew(shown, next)).toEqual([next[2], next[1], next[0]]);
  });
});
