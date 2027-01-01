import { describe, expect, it, vi } from 'vitest';
import type { ShimPreview } from '$lib/ipc/bindings';
import { mergeByLanguage } from './available';
import { marketplaceAnime, repoCounts, shimAvailable } from './builders';

const entry = (sourceId: string, kind: string, lang = 'en', supported = true) => ({
  sourceId,
  name: 'Demo',
  version: '1.0.0',
  lang,
  nsfw: false,
  iconUrl: null,
  supported,
  reason: supported ? null : 'TypeScript extensions are not supported',
  kind,
  installed: false,
});

const market: ShimPreview = {
  format: 'seanime',
  url: 'https://example.test/marketplace.json',
  name: 'example.test',
  entries: [
    entry('demo', 'manga'),
    entry('demo', 'anime'),
    entry('demo-torrent', 'torrent'),
    entry('demo-it', 'anime', 'it'),
    entry('demo-plugin', 'plugin'),
  ],
};

describe('Seanime marketplace', () => {
  it('offers streaming and torrent providers on the anime side, installed by kind and id', async () => {
    const install = vi.fn(async () => {});
    const items = marketplaceAnime(market, install);
    expect(items.map((i) => i.kind)).toEqual(['anime', 'anime', 'anime']);
    await items[0]!.install();
    expect(install).toHaveBeenCalledWith(market.url, 'anime:demo');
  });

  it('keeps a manga and an anime provider of one name apart and filters by language', () => {
    const rows = mergeByLanguage(shimAvailable(market, async () => {}).slice(0, 2), ['en']);
    expect(rows.map((r) => r.kind)).toEqual(['manga', 'anime']);
    const italian = marketplaceAnime(market, async () => {}).filter((i) => i.lang === 'it');
    expect(mergeByLanguage(italian, ['en'])).toEqual([]);
  });

  it("counts the streaming and torrent providers in the repository's line", () => {
    const manga = [{ installed: true }, { installed: false }];
    expect(repoCounts([...manga, ...marketplaceAnime(market, async () => {})])).toBe(
      '1 installed · 4 available',
    );
  });
});
