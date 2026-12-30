import { describe, expect, it } from 'vitest';
import {
  bodyNotice,
  detectFormat,
  FORMATS,
  formatInfo,
  NO_INDEX_MESSAGE,
  probeFolder,
  resolveLink,
  unwrapFormatLink,
} from './formats';

// The shared fixture (`contracts/fixtures/sources/format-links.json`): every case, and this computer's status column.
const fixtures = import.meta.glob('../../../../../contracts/fixtures/sources/format-links.json', {
  eager: true,
  import: 'default',
}) as Record<string, unknown>;
const spec = Object.values(fixtures)[0] as {
  cases: {
    name: string;
    url: string;
    fetched?: string;
    expect: { format: string | null; repoUrl: string | null; via?: string };
  }[];
  formats: Record<string, { status: Record<string, string>; message: string }>;
  messages: Record<string, string>;
  maxRequests: number;
  bodyNotices: { name: string; body: string; notice: string | null }[];
  pages: {
    name: string;
    link: string;
    responses: Record<string, string>;
    expect: { format?: string; url?: string; notice?: string } | null;
  }[];
};

describe('detectFormat', () => {
  it('reads the shared fixture', () => expect(spec.cases.length).toBeGreaterThanOrEqual(28));
  for (const c of spec?.cases ?? []) {
    it(c.name, () => {
      const got = detectFormat(c.url, c.fetched);
      expect(got.format).toBe(c.expect.format);
      expect(got.repoUrl).toBe(c.expect.repoUrl);
      expect(!!got.viaDetectLink).toBe(c.expect.via === 'detectLink');
    });
  }

  it('unwraps a format deep link to its repository address', () => {
    expect(unwrapFormatLink('hayase://extension?url=https%3A%2F%2Fexample.test%2Fm.json')).toBe(
      'https://example.test/m.json',
    );
    expect(unwrapFormatLink('https://example.test/m.json')).toBe('https://example.test/m.json');
    expect(unwrapFormatLink('suwatte://list')).toBe('suwatte://list');
  });
});

describe('the status table', () => {
  it('is the desktop column of the fixture', () => {
    expect(new Set(FORMATS.map((f) => f.id))).toEqual(new Set(Object.keys(spec.formats)));
    for (const f of FORMATS) {
      expect(f.status, f.id).toBe(spec.formats[f.id]?.status.desktop);
      if (f.status !== 'works') expect(f.message, f.id).toBe(spec.formats[f.id]?.message);
    }
  });
  it('says what is not here yet', () => {
    expect(formatInfo('kotatsu')?.status).toBe('works');
    expect(formatInfo('shosetsu')?.status).toBe('works');
    expect(formatInfo('tsundoku')?.status).toBe('works');
    expect(formatInfo('paperback')?.status).toBe('works');
    expect(formatInfo('sora')?.status).toBe('works');
  });
});

describe('probeFolder', () => {
  const files: Record<string, string> = {
    'https://example-sources.github.io/demo-mana/main/sources.json':
      '{"repositoryName":"Demo","sources":[{"id":"demo"}]}',
    'https://example-sources.github.io/demo-suwatte/main/runners.json': '{"runners":[{"id":"demo"}]}',
    'https://example-sources.github.io/demo-mihon/main/sources.json': '[{"pkg":"a","apk":"b"}]',
  };
  const fetchText = async (u: string) => files[u] ?? null;
  it('finds a Mana folder with or without a slash and a pasted file', async () => {
    for (const l of [
      'https://example-sources.github.io/demo-mana/main',
      'https://example-sources.github.io/demo-mana/main/',
      'https://example-sources.github.io/demo-mana/main/sources.json',
    ])
      expect((await probeFolder(l, fetchText))?.format).toBe('mana');
  });
  it('finds a Suwatte folder', async () => {
    expect(
      (await probeFolder('https://example-sources.github.io/demo-suwatte/main', fetchText))?.format,
    ).toBe('suwatte');
  });
  it('refuses a wrong shape and a page with no index', async () => {
    expect(await probeFolder('https://example-sources.github.io/demo-mihon/main', fetchText)).toBeNull();
    expect(await probeFolder('https://example-sources.github.io/demo-docs/main', fetchText)).toBeNull();
  });
});

describe('page links (fixture)', () => {
  it('has the shared wording', () => expect(NO_INDEX_MESSAGE).toBe(spec.messages.noIndex));
  for (const c of spec.bodyNotices) {
    it(`notice: ${c.name}`, () => {
      expect(bodyNotice(c.body)).toBe(c.notice ? spec.messages[c.notice] : null);
    });
  }
  for (const c of spec.pages) {
    it(c.name, async () => {
      const asked: string[] = [];
      const hit = await resolveLink(c.link, async (u) => {
        asked.push(u);
        return c.responses[u] ?? null;
      });
      expect(asked.length).toBeLessThanOrEqual(spec.maxRequests);
      if (!c.expect) expect(hit).toBeNull();
      else if (c.expect.notice) expect(hit).toEqual({ notice: spec.messages[c.expect.notice] });
      else expect(hit && 'format' in hit ? { format: hit.format, url: hit.url } : hit).toEqual(c.expect);
    });
  }
  it('a forge API that answers 403 only leaves less to go on', async () => {
    const hit = await resolveLink('https://github.com/example/demo-x', async (u) =>
      u.includes('api.github.com')
        ? null
        : u.endsWith('/HEAD/manifest.json')
          ? '{"scrapers":[{"id":"a"}]}'
          : null,
    );
    expect(hit && 'format' in hit && hit.format).toBe('nuvio');
  });
  it('finds an APK list that only its own published branch has (no index.pb)', async () => {
    const list = 'https://raw.githubusercontent.com/example/demo-ext/repo/index.min.json';
    const hit = await resolveLink('https://github.com/example/demo-ext', async (u) =>
      u === list ? '[{"pkg":"test.demo","apk":"demo-v1.apk","lang":"en"}]' : null,
    );
    expect(hit && 'format' in hit ? [hit.format, hit.url] : hit).toEqual(['mihon', list]);
  });
});
