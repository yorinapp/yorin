import { describe, expect, it } from 'vitest';
import { classifyServerBody, classifyServerLink, readServerRepo } from './repoLink';

// The shared cases every platform passes.
const files = import.meta.glob('../../../../../contracts/fixtures/yorin-server/repo-links.json', {
  eager: true,
  import: 'default',
}) as Record<string, { links: Case[]; bodies: BodyCase[] }>;
const fixture = Object.values(files)[0];

interface Case {
  name: string;
  input: string;
  expect: { kind: string; repoUrl: string | null };
}
interface BodyCase {
  name: string;
  url: string;
  body: string;
  pluginList: string | null;
  expect: { kind: string; pluginListUrl?: string };
}

describe('shared repo-links fixture', () => {
  it('is found', () => expect(fixture?.links.length).toBeGreaterThan(5));
  for (const c of fixture?.links ?? []) {
    it(c.name, () => {
      const got = classifyServerLink(c.input);
      expect(got.kind).toBe(c.expect.kind);
      expect(got.repoUrl ?? null).toBe(c.expect.repoUrl);
    });
  }
  for (const c of fixture?.bodies ?? []) {
    it(`body: ${c.name}`, () => {
      const got = classifyServerBody(c.url, c.body, c.pluginList);
      expect(got.kind).toBe(c.expect.kind);
      if (c.expect.pluginListUrl) expect(got.pluginListUrl).toBe(c.expect.pluginListUrl);
    });
  }
});

describe('readServerRepo', () => {
  const repo = '{"name":"Example","pluginLists":["plugins.json"]}';
  const list = '[{"internalName":"ExampleProvider","url":"https://cs.example.org/a.cs3"}]';
  it('reads the body, then the plugin list', async () => {
    const seen: string[] = [];
    const read = async (u: string) => (seen.push(u), u.endsWith('plugins.json') ? list : repo);
    const got = await readServerRepo('https://cs.example.org/repo.json', read);
    expect(got).toMatchObject({ kind: 'cloudstream', repoUrl: 'https://cs.example.org/repo.json' });
    expect(seen).toEqual(['https://cs.example.org/repo.json', 'https://cs.example.org/plugins.json']);
  });
  it('is none when the address answers nothing', async () => {
    expect((await readServerRepo('https://cs.example.org/repo.json', async () => null)).kind).toBe('none');
  });
});
