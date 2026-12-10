import { describe, expect, it, vi } from 'vitest';
import type { ExtensionInfo, LibraryEntry } from '$lib/api/types';
import type { MediaLibraryEntry, PluginRepo, StremioAddon } from '$lib/media/types';
import {
  addonsFor,
  asTab,
  describeRemoval,
  isOrphan,
  itemKey,
  mangaTitleCounts,
  matches,
  mediaKinds,
  mediaTitleCounts,
  normalizeUrl,
  planRemoval,
  pluginRepoItem,
  runRemoval,
  sectionsOf,
  serverItem,
  sourceTotals,
  suwayomiTitleCounts,
  sourcesOfRepo,
  validateRepoUrl,
  type ManageItem,
} from './manage';

const repo = (url: string, domain: 'manga' | 'media' = 'manga'): ManageItem => ({
  key: itemKey('repo', domain, url),
  type: 'repo',
  domain,
  id: url,
  name: url.split('/')[2]!,
  repoUrl: url,
});
const src = (id: string, repoUrl: string, domain: 'manga' | 'media' = 'manga'): ManageItem => ({
  key: itemKey('source', domain, id),
  type: 'source',
  domain,
  id,
  name: id,
  repoUrl,
});
const addon = (id: string): ManageItem => ({
  key: itemKey('addon', 'media', id),
  type: 'addon',
  domain: 'media',
  id,
  name: id,
  repoUrl: '',
});

const A = 'https://a.example/index.json';
const B = 'https://b.example/index.json';

describe('grouping', () => {
  it('puts media sources on the tabs their types name, unknown on both', () => {
    expect(mediaKinds(['anime'])).toEqual(['anime']);
    expect(mediaKinds(['movie', 'tv'])).toEqual(['movies']);
    expect(mediaKinds(['Anime', 'series'])).toEqual(['anime', 'movies']);
    expect(mediaKinds([])).toEqual(['anime', 'movies']);
    expect(mediaKinds(['music'])).toEqual(['anime', 'movies']);
  });

  it('lists add-ons on both video tabs, never on Manga', () => {
    const list = [
      { key: 'k', anime: 'kitsu' },
      { key: 'n', anime: 'none' },
    ] as StremioAddon[];
    expect(addonsFor(list, 'movies')).toHaveLength(2);
    expect(addonsFor(list, 'anime')).toHaveLength(2);
    expect(addonsFor(list, 'manga')).toEqual([]);
  });

  it('maps a repo to its installed sources, ignoring slashes and host case', () => {
    const installed = [src('x', A), src('y', 'https://A.example/index.json/'), src('z', B)];
    expect(sourcesOfRepo(A, installed).map((s) => s.id)).toEqual(['x', 'y']);
    expect(normalizeUrl(' https://A.example/x/ ')).toBe('https://a.example/x');
  });

  it('flags installed sources whose repo is gone', () => {
    expect(isOrphan(A, [{ url: A }])).toBe(false);
    expect(isOrphan(A, [{ url: B }])).toBe(true);
    expect(isOrphan('', [])).toBe(false);
  });

  it('searches word by word, without accents', () => {
    expect(matches('', 'anything')).toBe(true);
    expect(matches('manga dex', 'MangaDex', 'mangadex.org')).toBe(true);
    expect(matches('pokemon', 'Pokémon')).toBe(true);
    expect(matches('dex en', 'MangaDex', 'English')).toBe(true);
    expect(matches('xyz', 'MangaDex')).toBe(false);
  });
});

describe('library titles per source', () => {
  it('counts manga titles per extension through its source ids', () => {
    const exts = [
      { pkg: 'p1', sources: [{ id: '1' }, { id: '2' }] },
      { pkg: 'p2', sources: [{ id: '3' }] },
    ] as ExtensionInfo[];
    const lib = [{ sourceId: '1' }, { sourceId: '2' }, { sourceId: '9' }] as LibraryEntry[];
    const counts = mangaTitleCounts(lib, exts);
    expect(counts.get('p1')).toBe(2);
    expect(counts.has('p2')).toBe(false);
  });

  it('counts media titles per source id (sources, servers and shared folders)', () => {
    const lib = [
      { sourceId: '10' },
      { sourceId: '10' },
      { sourceId: '42' },
      { sourceId: '' },
    ] as MediaLibraryEntry[];
    const counts = mediaTitleCounts(lib);
    expect(counts.get('10')).toBe(2);
    expect(counts.get('42')).toBe(1);
    expect(counts.size).toBe(2);
  });

  it('counts manga titles per Suwayomi server through its sources', () => {
    const servers = [
      { serverId: 's1', sources: [{ id: '1' }, { id: '2' }] },
      { serverId: 's2', sources: [{ id: '3' }] },
    ];
    const lib = [{ sourceId: '1' }, { sourceId: '2' }, { sourceId: '9' }] as LibraryEntry[];
    const counts = suwayomiTitleCounts(lib, servers);
    expect(counts.get('s1')).toBe(2);
    expect(counts.has('s2')).toBe(false);
  });
});

describe('removal plan', () => {
  const installed = [src('x', A), src('y', A), src('z', B), src('m', A, 'media')];

  it('removes a repo with its installed sources of the same kind', () => {
    const p = planRemoval([repo(A)], installed, true);
    expect(p.repos).toHaveLength(1);
    expect(p.sources.map((s) => s.id)).toEqual(['x', 'y']);
    expect(p.repoSourceCount).toBe(2);
    expect(p.selectedCount).toBe(1);
  });

  it('keeps the sources when asked to', () => {
    const p = planRemoval([repo(A)], installed, false);
    expect(p.sources).toEqual([]);
    expect(p.repoSourceCount).toBe(2);
    expect(describeRemoval(p).message).toContain('stay installed');
  });

  it('does not double-count a source picked together with its repo', () => {
    const p = planRemoval([repo(A), src('x', A), src('x', A)], installed, true);
    expect(p.sources.map((s) => s.id)).toEqual(['x', 'y']);
    expect(p.repoSourceCount).toBe(1);
    expect(p.selectedCount).toBe(2);
  });

  it('adds up the library titles of every removed source', () => {
    const counts = new Map([
      [itemKey('source', 'manga', 'x'), 3],
      [itemKey('source', 'manga', 'z'), 5],
    ]);
    const p = planRemoval([repo(A)], installed, true, counts);
    expect(p.titles).toBe(3);
    const d = describeRemoval(p);
    expect(d.title).toBe('Remove a.example?');
    expect(d.message).toMatch(/3 titles in your library come from these sources\. They stay in your library/);
    expect(d.confirm).toBe('Remove');
  });

  it('words a mixed multi-selection', () => {
    const p = planRemoval([src('z', B), addon('cinemeta'), addon('seeder')], installed, true);
    const d = describeRemoval(p);
    expect(d.title).toBe('Remove 1 source, 2 add-ons?');
    expect(d.message).toBe('Titles in your library stay.');
    expect(d.confirm).toBe('Remove 3');
  });

  it('removes a server, counts its titles and says they stay', () => {
    const sv = serverItem('suwayomi', 's1', 'Home server');
    const p = planRemoval([sv], installed, true, new Map([[sv.key, 4]]));
    expect(p.servers).toEqual([sv]);
    expect(p.sources).toEqual([]);
    expect(p.titles).toBe(4);
    const d = describeRemoval(p);
    expect(d.title).toBe('Remove Home server?');
    expect(d.message).toContain('forgets the server and its sign-in');
    expect(d.message).toMatch(/4 titles in your library come from this server\. They stay in your library/);
    expect(d.message).toContain('add the server again');
  });

  it('words several servers and a plugin repository', () => {
    const plugin = pluginRepoItem({ url: 'https://p.example/manifest.json', name: 'Plugs' } as PluginRepo);
    const p = planRemoval(
      [serverItem('jellyfin', '1', 'Jelly'), serverItem('share', '2', 'NAS'), plugin],
      installed,
      true,
    );
    const d = describeRemoval(p);
    expect(d.title).toBe('Remove 1 repository, 2 servers?');
    expect(d.message).toContain('the servers and their sign-ins');
    expect(d.message).toContain('providers stop finding streams');
    expect(d.confirm).toBe('Remove 3');
    expect(p.repoSourceCount).toBe(0);
  });

  it('runs sources, then add-ons, servers, then repos, and carries on after a failure', async () => {
    const order: string[] = [];
    const p = planRemoval([repo(A), addon('t'), serverItem('share', 'sh', 'NAS')], installed, true);
    const result = await runRemoval(p, {
      removeSource: vi.fn(async (i) => {
        order.push(i.id);
        if (i.id === 'x') throw new Error('locked');
      }),
      removeAddon: vi.fn(async (i) => void order.push(i.id)),
      removeServer: vi.fn(async (i) => void order.push(i.id)),
      removeRepo: vi.fn(async (i) => void order.push(i.id)),
    });
    expect(order).toEqual(['x', 'y', 't', 'sh', A]);
    expect(result.removed.map((i) => i.id)).toEqual(['y', 't', 'sh', A]);
    expect(result.failed.map((f) => f.item.id)).toEqual(['x']);
  });
});

describe('repo address', () => {
  it('checks the address before adding', () => {
    expect(validateRepoUrl('', [], true)).toMatch(/Paste/);
    expect(validateRepoUrl('nope', [], true)).toMatch(/web address/);
    expect(validateRepoUrl('ftp://x.org/i.json', [], true)).toMatch(/https/);
    expect(validateRepoUrl('https://x.org/i', [], true)).toMatch(/\.json/);
    expect(validateRepoUrl('https://x.org/i', [], false)).toBeNull();
    expect(validateRepoUrl(`  ${A.replace('a.example', 'A.EXAMPLE')} `, [{ url: A }], true)).toMatch(
      /already/,
    );
  });
});

describe('tabs and totals', () => {
  it('reads ?kind= as a tab, anything else opens All', () => {
    expect(asTab('all')).toBe('all');
    expect(asTab('movies')).toBe('movies');
    expect(asTab('novels')).toBe('novels');
    expect(asTab('books')).toBe('books');
    expect(asTab('plugins')).toBeNull();
    expect(asTab(null)).toBeNull();
  });

  it('marks each item with the sections it serves', () => {
    expect(sectionsOf('manga')).toEqual(['manga']);
    expect(sectionsOf('suwayomi')).toEqual(['manga']);
    expect(sectionsOf('jellyfin')).toEqual(['anime', 'movies']);
    expect(sectionsOf('media', ['anime'])).toEqual(['anime']);
    expect(sectionsOf('plugin')).toEqual(['anime', 'movies']);
  });

  it('counts installed sources with add-ons, servers, and updates', () => {
    const t = sourceTotals(
      [
        { installed: true, hasUpdate: true },
        { installed: true, hasUpdate: false },
        { installed: false, hasUpdate: true },
      ],
      3,
      2,
    );
    expect(t).toEqual({ sources: 5, servers: 2, updates: 1 });
  });
});
