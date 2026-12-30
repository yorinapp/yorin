import { describe, expect, it } from 'vitest';
import fixture from '../../../../../contracts/fixtures/sources/language-groups.json';
import {
  groupSources,
  isVisible,
  LANGUAGE_NAMES,
  langCode,
  opens,
  pickDetail,
  rowDetail,
  stripLanguage,
  visibleSources,
  type LangSource,
} from './languageGroups';

type Raw = { id: string; name: string; lang: string; repository?: string; package?: string };
const source = (s: Raw): LangSource => ({
  id: s.id,
  name: s.name,
  lang: s.lang,
  repo: s.repository,
  pkg: s.package,
});
/** The fixture names a count or names; ours is the words. */
const label = (code: string) => `<${langCode(code)}>`;
const words = (d: { language?: string; languages?: number; names?: string[] }) =>
  d.names
    ? d.names.map((n) => `<${n}>`).join(', ')
    : d.language
      ? `<${d.language}>`
      : `${d.languages} languages`;

describe('language-groups.json', () => {
  it('language names', () => expect(LANGUAGE_NAMES).toEqual(fixture.languageNames));

  it.each(fixture.strip)('strip %s (%s)', (name, lang, expected) => {
    expect(stripLanguage(name!, lang!)).toBe(expected);
  });

  it.each(fixture.group)('group: $name', (c) => {
    expect(
      groupSources((c.sources as Raw[]).map(source)).map((g) => ({
        id: g.key,
        name: g.name,
        ids: g.all.map((s) => s.id),
      })),
    ).toEqual(c.expect);
  });

  it.each(fixture.choose)('choose: $name', (c) => {
    const all = (c.sources as Raw[]).map(source);
    const visible = visibleSources(all, c.languages, c.showEvery);
    const want = c.expect as {
      visible: string[];
      opens: string | null;
      rowDetail: { language?: string; languages?: number } | null;
      hidden: number;
    };
    expect(visible.map((s) => langCode(s.lang))).toEqual(want.visible);
    const open = opens(visible, c.lastUsed);
    expect(open ? langCode(open.lang) : null).toBe(want.opens);
    expect(visible.length ? rowDetail(visible, label) : null).toBe(
      want.rowDetail ? words(want.rowDetail) : null,
    );
    expect(all.filter((s) => !isVisible(s.lang, c.languages, c.showEvery))).toHaveLength(want.hidden);
  });

  const picks = fixture.pickDetail as unknown as [string[], Parameters<typeof words>[0]][];
  it.each(picks)('pick detail %#', (codes, expected) => {
    expect(pickDetail(codes, label)).toBe(words(expected));
  });
});
