import { describe, expect, it } from 'vitest';
import { apkFamily, detectLink, looksLikeLink } from './detect';
import { groupAvailable, tickedIds, visibleRows, type AvailableSource } from './group';
import { health, healthSummary } from './health';

// The shared fixtures (`contracts/fixtures/sources/`) when they exist; the cases below follow the spec either way.
const fixtures = import.meta.glob('../../../../../contracts/fixtures/sources/*.json', {
  eager: true,
  import: 'default',
}) as Record<string, unknown>;
const fixture = (name: string) => fixtures[`../../../../../contracts/fixtures/sources/${name}`] as unknown;

describe('detectLink', () => {
  const cases: [string, string | undefined, string][] = [
    ['https://example.org/manga/index.json', undefined, 'mangaRepo'],
    ['https://example.org/manga/index.min.json', undefined, 'aidokuList'],
    ['https://example.org/media/media.json', undefined, 'mediaRepo'],
    ['https://example.org/novels/plugins.json', undefined, 'novelRepo'],
    ['https://example.org/skystream/repo.json', undefined, 'skystreamRepo'],
    ['https://addon.example.org/manifest.json', undefined, 'stremioAddon'],
    ['stremio://addon.example.org/manifest.json', undefined, 'stremioAddon'],
    ['https://addon.example.org/manifest.json', '{"scrapers":[{"id":"a"}]}', 'nuvioRepo'],
    ['https://example.org/opds/v1.2/catalog', undefined, 'opdsServer'],
    ['http://192.168.1.20:8096', undefined, 'jellyfinServer'],
    ['http://192.168.1.20:4567', undefined, 'suwayomiServer'],
    ['https://example.org/anything', undefined, 'unknown'],
    ['not a link', undefined, 'unknown'],
    ['', undefined, 'unknown'],
  ];
  for (const [url, fetched, kind] of cases) {
    it(`${url || '(empty)'} → ${kind}`, () => expect(detectLink(url, fetched)).toBe(kind));
  }
  it('tells a link from a search', () => {
    expect(looksLikeLink(' https://example.org/a ')).toBe(true);
    expect(looksLikeLink('moonleaf comics')).toBe(false);
  });

  // The shared cases (contracts/fixtures/sources/detect-cases.json), one test each.
  const shared = fixture('detect-cases.json') as {
    cases?: { name: string; url: string; fetched?: string; expect: string; apk?: string }[];
  };
  it.skipIf(!shared?.cases)('has the shared detect cases', () =>
    expect(shared.cases!.length).toBeGreaterThan(0),
  );
  for (const c of shared?.cases ?? []) {
    it(`fixture: ${c.name}`, () => {
      expect(detectLink(c.url, c.fetched ?? null)).toBe(c.expect);
      if (c.apk) expect(apkFamily(c.url, c.fetched ?? null)).toBe(c.apk);
    });
  }
});

describe('groupAvailable', () => {
  const src = (id: string, lang: string, over: Partial<AvailableSource> = {}): AvailableSource => ({
    id,
    name: id,
    lang,
    ...over,
  });
  it('puts your languages first, in your order, and folds the rest by size', () => {
    const g = groupAvailable(
      [src('a', 'fr'), src('b', 'fr'), src('c', 'ja'), src('d', 'en'), src('e', 'de')],
      ['ja', 'en'],
    );
    expect(g.sections.map((s) => s.lang)).toEqual(['ja', 'en', 'fr', 'de']);
    expect(g.sections.map((s) => s.open)).toEqual([true, true, false, false]);
  });
  it('lists popular first, then by name', () => {
    const g = groupAvailable([src('b', 'en'), src('a', 'en'), src('z', 'en', { popular: true })], ['en']);
    expect(g.sections[0]!.sources.map((s) => s.id)).toEqual(['z', 'a', 'b']);
  });
  it('leaves out what the device cannot run, and counts it', () => {
    const g = groupAvailable([src('a', 'en'), src('b', 'en', { runnable: false })], ['en']);
    expect(g.leftOut).toBe(1);
    expect(g.total).toBe(1);
  });

  type Case = {
    name: string;
    languages: string[];
    order?: 'popular' | 'az' | 'newest';
    sources: AvailableSource[];
    expect: {
      leftOut: number;
      total: number;
      sections: {
        lang: string;
        open: boolean;
        count: number;
        ids: string[];
        visible: number;
        more: number;
        ticked: string[];
      }[];
    };
  };
  const shared = fixture('group-cases.json') as { cases?: Case[] };
  it.skipIf(!shared?.cases)('has the shared group cases', () =>
    expect(shared.cases!.length).toBeGreaterThan(0),
  );
  for (const c of shared?.cases ?? []) {
    it(`fixture: ${c.name}`, () => {
      const g = groupAvailable(c.sources, c.languages, c.order);
      expect(g.leftOut).toBe(c.expect.leftOut);
      expect(g.total).toBe(c.expect.total);
      expect(
        g.sections.map((s) => ({
          lang: s.lang,
          open: s.open,
          count: s.count,
          ids: s.sources.map((x) => x.id),
          visible: visibleRows(s),
          more: s.count - visibleRows(s),
          ticked: s.open ? s.sources.filter((x) => x.popular).map((x) => x.id) : [],
        })),
      ).toEqual(c.expect.sections);
      expect(tickedIds(g)).toEqual(c.expect.sections.flatMap((s) => s.ticked));
    });
  }
});

describe('health', () => {
  it('says Working when nothing is wrong', () => expect(health({}).label).toBe('Working'));
  it('says Update ready with an Update action', () => {
    expect(health({ hasUpdate: true })).toMatchObject({ label: 'Update ready', action: 'update' });
  });
  it('says Not loading with the reason, and Open site for a site check', () => {
    expect(health({ broken: 'The script no longer matches the repo.' })).toMatchObject({
      label: 'Not loading',
      action: 'reinstall',
    });
    expect(health({ broken: 'Cloudflare check needed', siteUrl: 'https://x.example' })).toMatchObject({
      action: 'open-site',
    });
  });
  it('covers servers, add-ons and unverified repos', () => {
    expect(health({ unreachable: true })).toMatchObject({ label: "Can't reach it", action: 'retry' });
    expect(health({ needsLink: true })).toMatchObject({
      label: 'Needs its private link',
      action: 'add-link',
    });
    expect(health({ unverified: true }).label).toBe('Unverified repo');
    expect(health({ slow: true }).label).toBe('Slow lately');
  });
  it('summarises for the subtitle', () => {
    expect(healthSummary([{ health: health({}) }, { health: health({ broken: 'x' }) }])).toBe(
      'all working but 1',
    );
    expect(healthSummary([{ health: health({}) }])).toBe('all working');
  });
});
