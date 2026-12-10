import { describe, expect, it } from 'vitest';
import fixture from '../../../../../contracts/fixtures/novels/reader/settings-cases.json';
import {
  addProfile,
  applyNovelPrefs,
  effectiveTheme,
  lowContrast,
  novelDefaults,
  novelSections,
  novelThemes,
  sanitizeNovelPrefs,
  sectionDefaults,
  themeColours,
  contrastRatio,
  type NovelPrefs,
} from './prefs';

type Case = { name: string; prev?: unknown; input: unknown; expected: Record<string, unknown> };
const fx = fixture as unknown as {
  defaults: Record<string, unknown>;
  cases: Case[];
  profiles: {
    cases: { name: string; input: string; expected: { name: string; settings: Record<string, unknown> }[] }[];
  };
};

const stored = (p: NovelPrefs) => {
  const { profiles: _profiles, ...rest } = p;
  return rest;
};

describe('novel prefs against the contract fixture', () => {
  it('has every stored key, defaults as the contract; followSystem stays on', () => {
    expect(stored(novelDefaults)).toEqual({ ...fx.defaults, followSystem: true });
    expect(Object.values(novelSections).flat().sort()).toEqual(Object.keys(fx.defaults).sort());
  });

  // The contract starts from its defaults (followSystem false), applies `prev`, then `input`.
  const start: NovelPrefs = { ...novelDefaults, followSystem: false };
  for (const c of fx.cases) {
    it(c.name, () => {
      const prev = c.prev === undefined ? start : applyNovelPrefs(start, c.prev);
      expect(stored(applyNovelPrefs(prev, c.input))).toEqual({ ...fx.defaults, ...c.expected });
    });
  }

  it('reads old stored keys and the cases for them', () => {
    expect(sanitizeNovelPrefs({ justify: true, margin: 'l' })).toMatchObject({
      align: 'justify',
      marginH: 56,
      marginV: 24,
    });
    expect(sanitizeNovelPrefs({ margin: 's', marginH: 40 })).toMatchObject({ marginH: 40 });
    expect(sanitizeNovelPrefs(null)).toEqual(novelDefaults);
    expect(sanitizeNovelPrefs({ font: 'comic', fontSize: 99 })).toMatchObject({
      font: 'newsreader',
      fontSize: 40,
    });
  });

  for (const c of fx.profiles.cases) {
    it(`profiles: ${c.name}`, () => {
      const got = sanitizeNovelPrefs({ profiles: c.input }).profiles;
      expect(got).toEqual(
        c.expected.map((p) => ({ name: p.name, settings: { ...fx.defaults, ...p.settings } })),
      );
    });
  }
});

describe('novel prefs', () => {
  it('follows the system theme only when asked to', () => {
    const p = { ...novelDefaults, theme: 'sepia' as const };
    expect(effectiveTheme({ ...p, followSystem: true }, true)).toBe('night');
    expect(effectiveTheme({ ...p, followSystem: true }, false)).toBe('paper');
    expect(effectiveTheme({ ...p, followSystem: false }, true)).toBe('sepia');
    expect(effectiveTheme({ ...p, followSystem: true, nightTheme: 'custom' }, true)).toBe('custom');
  });

  it('keeps all four reading themes at 4.5:1 or better', () => {
    for (const t of novelThemes) expect(contrastRatio(t.bg, t.ink)).toBeGreaterThanOrEqual(4.5);
  });

  it('adjusts custom colours and says so', () => {
    const p = { ...novelDefaults, customBg: '#FFFFFF', customFg: '#777777' };
    expect(lowContrast(p.customFg, p.customBg)).toBe(true);
    expect(themeColours(p, 'custom').fg).toBe('#717171');
    expect(themeColours(p, 'paper').bg).toBe('#FBF8F1');
  });

  it('adds up to five profiles with unique names', () => {
    let p = novelDefaults;
    for (const n of ['A', 'B', 'C', 'D', 'E']) {
      const next = addProfile(p, n);
      expect(next).not.toBeNull();
      p = { ...p, profiles: next! };
    }
    expect(addProfile(p, 'F')).toBeNull();
    expect(addProfile({ ...p, profiles: p.profiles.slice(0, 1) }, 'a')).toBeNull();
  });

  it('resets a section to its defaults', () => {
    expect(sectionDefaults('page')).toEqual({
      marginH: 32,
      marginV: 24,
      maxWidth: 70,
      columns: 'auto',
      mode: 'paged',
    });
  });
});
