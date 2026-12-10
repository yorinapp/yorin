import { describe, expect, it } from 'vitest';
import type { MangaCard, SourceInfo } from '$lib/api/types';
import { BatchModel, type BatchServices } from './batch.svelte';
import {
  bestMatch,
  cleanTitle,
  encodeOrder,
  hasFlag,
  isAhead,
  matchEntries,
  moveEntry,
  parseOrder,
  similarity,
  sourceEntries,
  summaryOf,
  summaryText,
  withFlag,
  MATCH_THRESHOLD,
  MIGRATE_ALL,
  MIGRATE_CATEGORIES,
  MIGRATE_CHAPTERS,
  MIGRATE_TRACKING,
} from './logic';
import * as q from './queue';
import type { Candidate, Series } from './queue';

const source = (id: number, name: string, lang: string, extra: Partial<SourceInfo> = {}): SourceInfo => ({
  id: String(id),
  name,
  lang,
  baseUrl: '',
  supportsLatest: true,
  pkg: 'x',
  iconUrl: null,
  nsfw: false,
  isLocal: false,
  ...extra,
});

describe('source order', () => {
  const sources = [
    source(1, 'Bato', 'en'),
    source(2, 'Kurofune', 'en'),
    source(3, 'Kagane', 'all'),
    source(4, 'Lector', 'es'),
    source(5, 'Own', 'en'),
  ];
  const langs = new Set(['all', 'en']);

  it('enables every visible source when nothing is saved', () => {
    const entries = sourceEntries({
      sources,
      saved: '',
      hidden: new Set(['1']),
      languages: langs,
      excluding: '5',
    });
    expect(entries.map((e) => e.source.id)).toEqual(['3', '2', '1']);
    expect(entries.map((e) => e.enabled)).toEqual([true, true, false]);
  });

  it('puts the saved order first, then the rest', () => {
    const entries = sourceEntries({ sources, saved: '1/3', languages: langs });
    expect(entries.map((e) => e.source.id)).toEqual(['1', '3', '2', '5']);
    expect(entries.map((e) => e.enabled)).toEqual([true, true, false, false]);
    expect(encodeOrder(entries)).toBe('1/3');
  });

  it("parses J2K's format", () => {
    expect(parseOrder('12/-3/x/4')).toEqual(['12', '-3', '4']);
    expect(parseOrder('')).toEqual([]);
  });

  it('leaves out the Local source and keeps 63-bit ids exact', () => {
    const big = source(0, 'Big', 'en', { id: '9007199254740993' });
    const entries = sourceEntries({
      sources: [source(0, 'Local', 'en', { isLocal: true }), big],
      saved: '9007199254740993',
    });
    expect(entries.map((e) => e.source.name)).toEqual(['Big']);
    expect(encodeOrder(entries)).toBe('9007199254740993');
  });

  it('matches and reorders', () => {
    const entries = sourceEntries({ sources, saved: '', languages: langs });
    const matched = matchEntries(entries, (s) => s.id === '1');
    expect(matched.map((e) => [e.source.id, e.enabled])).toEqual([
      ['1', true],
      ['3', false],
      ['2', false],
      ['5', false],
    ]);
    expect(moveEntry(matched, 0, 2).map((e) => e.source.id)).toEqual(['3', '2', '1', '5']);
    expect(moveEntry(matched, 0, 9)).toBe(matched);
  });
});

describe('carry-over flags', () => {
  it('sets and clears bits', () => {
    expect(MIGRATE_ALL).toBe(7);
    const flags = withFlag(MIGRATE_ALL, MIGRATE_CATEGORIES, false);
    expect(flags).toBe(MIGRATE_CHAPTERS | MIGRATE_TRACKING);
    expect(hasFlag(flags, MIGRATE_CATEGORIES)).toBe(false);
    expect(withFlag(flags, MIGRATE_CATEGORIES, true)).toBe(MIGRATE_ALL);
  });
});

describe('chapter summary', () => {
  it('counts and finds the latest known number', () => {
    const s = summaryOf([3, 1, -1, 2.5]);
    expect(s).toEqual({ count: 4, latest: 3 });
    expect(summaryText(s)).toBe('4 chapters · latest 3');
    expect(summaryText(summaryOf([-1]))).toBe('1 chapter');
    expect(summaryText(summaryOf([10.5]))).toBe('1 chapter · latest 10.5');
    expect(summaryText(summaryOf([]))).toBe('0 chapters');
  });

  it('is ahead with a newer chapter or more chapters', () => {
    const current = { count: 100, latest: 100 };
    expect(isAhead({ count: 90, latest: 120 }, current)).toBe(true);
    expect(isAhead({ count: 120, latest: 99 }, current)).toBe(false);
    expect(isAhead({ count: 101, latest: 100 }, current)).toBe(true);
    expect(isAhead({ count: 5, latest: null }, { count: 4, latest: null })).toBe(true);
  });
});

describe('title match', () => {
  it('cleans brackets, punctuation and case', () => {
    expect(cleanTitle('Solo Leveling (Official) [HQ]')).toBe('solo leveling');
    expect(cleanTitle('Kaguya-sama: Love Is War!')).toBe('kaguya sama love is war');
    // Only brackets: the text inside is kept rather than nothing.
    expect(cleanTitle('[Oneshot]')).toBe('oneshot');
  });

  it('scores equal strings 1 and unrelated ones low', () => {
    expect(similarity('berserk', 'berserk')).toBe(1);
    expect(similarity('berserk', 'one piece')).toBeLessThan(MATCH_THRESHOLD);
    expect(similarity('', '')).toBe(1);
  });

  it('picks the closest title above the threshold', () => {
    const candidates = ['One Punch-Man', 'One Piece (Colored)', 'Onepiece Party'];
    expect(bestMatch('One Piece', candidates, (c) => c)).toBe('One Piece (Colored)');
  });

  it('refuses when nothing is close enough', () => {
    expect(bestMatch('Berserk', ['Vagabond', 'Kingdom'], (c) => c)).toBeNull();
    expect(bestMatch('Berserk', [], (c: string) => c)).toBeNull();
  });
});

const series = (id: number, title: string, sourceId = '1'): Series => ({
  id,
  sourceId,
  title,
  thumbnailUrl: null,
});
const candidate = (id: number, title: string): Candidate => ({
  id,
  title,
  thumbnailUrl: null,
  sourceId: '2',
  sourceName: 'S',
  chapters: null,
});

describe('batch queue', () => {
  it('counts searches, matches and ready items', () => {
    const items = q.createItems([series(1, 'A'), series(2, 'B'), series(3, 'C'), series(1, 'A')]);
    expect(items).toHaveLength(3);
    expect(q.isSearching(items)).toBe(true);
    expect(q.startNextSearch(items)?.series.id).toBe(1);
    expect(q.find(items, 1)?.search).toBe('searching');
    q.setResult(items, 1, candidate(11, 'A'));
    q.startNextSearch(items);
    q.setResult(items, 2, null);
    expect(q.searchedCount(items)).toBe(2);
    expect(q.foundCount(items)).toBe(1);
    expect(q.ready(items).map((i) => i.series.id)).toEqual([1]);
    q.stopSearching(items);
    expect(q.isSearching(items)).toBe(false);
    expect(q.find(items, 3)?.search).toBe('notFound');
  });

  it('skips and chooses by hand', () => {
    const items = q.createItems([series(1, 'A'), series(2, 'B')]);
    q.setResult(items, 1, candidate(11, 'A'));
    q.setSkipped(items, 1, true);
    expect(q.ready(items)).toEqual([]);
    q.choose(items, 1, candidate(11, 'A'));
    expect(q.ready(items).map((i) => i.series.id)).toEqual([1]);
    q.setChapters(items, 1, 11, { count: 5, latest: 5 });
    expect(q.find(items, 1)?.candidate?.chapters?.count).toBe(5);
  });

  it('drops a chapter count for a match that was replaced meanwhile', () => {
    const items = q.createItems([series(1, 'A')]);
    q.setResult(items, 1, candidate(11, 'A'));
    q.choose(items, 1, candidate(12, 'A'));
    q.setChapters(items, 1, 12, { count: 3, latest: 3 });
    q.setChapters(items, 1, 11, { count: 9, latest: 9 });
    expect(q.find(items, 1)?.candidate?.chapters?.count).toBe(3);
  });

  it('summarises and retries', () => {
    const items = q.createItems([series(1, 'A'), series(2, 'B'), series(3, 'C')]);
    q.setResult(items, 1, candidate(11, 'A'));
    q.setResult(items, 2, candidate(12, 'B'));
    q.setResult(items, 3, null);
    q.setOutcome(items, 1, 'migrated');
    q.setOutcome(items, 2, 'failed', 'offline');
    expect(q.summarize(items)).toEqual({ migrated: 1, skipped: 1, failed: 1 });
    expect(q.failedIds(items)).toEqual([2]);
    expect(q.ready(items).map((i) => i.series.id)).toEqual([2]);
    q.retryFailed(items);
    expect(q.find(items, 2)?.outcome).toBe('pending');
    q.setOutcome(items, 2, 'migrating');
    q.resetInterrupted(items);
    expect(q.find(items, 2)?.outcome).toBe('pending');
  });
});

describe('batch model', () => {
  const sources = [source(2, 'First', 'en'), source(3, 'Second', 'en')];
  const card = (title: string): MangaCard => ({
    id: Math.abs([...title].reduce((h, c) => h * 31 + c.charCodeAt(0), 7)) % 100000,
    sourceId: '0',
    url: `/${title}`,
    title,
    thumbnailUrl: null,
    inLibrary: false,
  });
  const tick = () => new Promise((r) => setTimeout(r, 2));

  function setup(results: (source: string, query: string) => string[], failMigration = new Set<number>()) {
    const probe = { running: 0, peak: 0, queries: [] as string[], migrated: [] as number[] };
    const services: BatchServices = {
      search: async (s, query) => {
        probe.running++;
        probe.peak = Math.max(probe.peak, probe.running);
        probe.queries.push(`${s.id}:${query}`);
        await tick();
        probe.running--;
        return results(s.id, query).map(card);
      },
      chapters: async () => ({ count: 3, latest: 3 }),
      migrate: async (s) => {
        if (failMigration.has(s.id)) throw new Error('The source is missing');
        probe.migrated.push(s.id);
      },
    };
    return { probe, services };
  }

  it('searches sources in priority order and takes the first good match', async () => {
    const { probe, services } = setup((src, query) => {
      if (src === '2' && query === 'Berserk') return ['Berserk'];
      if (src === '2' && query === 'Vagabond') return ['Kingdom'];
      if (src === '3' && query === 'Vagabond') return ['Vagabond (Official)'];
      return [];
    });
    const model = new BatchModel(
      [series(1, 'Berserk'), series(2, 'Vagabond'), series(3, 'Unknown Title')],
      sources,
      services,
    );
    await model.startSearching(2);
    expect(q.find(model.items, 1)?.candidate?.sourceId).toBe('2');
    expect(q.find(model.items, 2)?.candidate?.sourceId).toBe('3');
    expect(q.find(model.items, 2)?.candidate?.title).toBe('Vagabond (Official)');
    expect(q.find(model.items, 3)?.search).toBe('notFound');
    expect(q.find(model.items, 1)?.candidate?.chapters?.count).toBe(3);
    // Berserk matched on the first source, so the second was never asked.
    expect(probe.queries).not.toContain('3:Berserk');
    expect(probe.peak).toBeLessThanOrEqual(2);
  });

  it("skips a series' own source", async () => {
    const { probe, services } = setup(() => []);
    const model = new BatchModel([series(1, 'Berserk', '2')], sources, services);
    await model.startSearching();
    expect(probe.queries).toEqual(['3:Berserk']);
  });

  it('limits concurrent searches', async () => {
    const { probe, services } = setup(() => []);
    const many = Array.from({ length: 12 }, (_, i) => series(i + 1, `Series ${i + 1}`));
    const model = new BatchModel(many, sources, services);
    await model.startSearching(3);
    expect(probe.peak).toBeLessThanOrEqual(3);
    expect(probe.peak).toBeGreaterThanOrEqual(2);
    expect(model.searched).toBe(12);
  });

  it('stops searching: what is left has no match', async () => {
    const { services } = setup((_, query) => [query]);
    const model = new BatchModel(
      Array.from({ length: 6 }, (_, i) => series(i + 1, `Series ${i + 1}`)),
      sources,
      services,
    );
    const run = model.startSearching(1);
    model.stopSearching();
    await run;
    expect(model.searching).toBe(false);
    expect(model.found).toBe(0);
  });

  it('migrates ready items and reports failures', async () => {
    const { probe, services } = setup((_, query) => [query], new Set([2]));
    const model = new BatchModel(
      [series(1, 'Berserk'), series(2, 'Monster'), series(3, 'Pluto')],
      sources,
      services,
    );
    await model.startSearching();
    model.setSkipped(3, true);
    await model.migrateAll();
    expect(model.phase).toBe('finished');
    expect(probe.migrated).toEqual([1]);
    expect(model.summary).toEqual({ migrated: 1, skipped: 1, failed: 1 });
    expect(q.find(model.items, 2)?.error).toBe('The source is missing');
    model.retryFailed();
    expect(model.phase).toBe('matching');
    expect(model.ready.map((i) => i.series.id)).toEqual([2]);
  });

  it('cancel lets the running ones finish and leaves the rest pending', async () => {
    const { probe, services } = setup((_, query) => [query]);
    const model = new BatchModel(
      Array.from({ length: 5 }, (_, i) => series(i + 1, `Series ${i + 1}`)),
      sources,
      services,
    );
    await model.startSearching();
    const run = model.migrateAll(1);
    model.cancelMigration();
    await run;
    expect(model.cancelled).toBe(true);
    expect(probe.migrated.length).toBeLessThan(5);
    expect(model.items.some((i) => i.outcome === 'migrating')).toBe(false);
  });

  it('a manual pick un-skips and counts chapters', async () => {
    const { services } = setup(() => []);
    const model = new BatchModel([series(1, 'Berserk')], sources, services);
    await model.startSearching();
    expect(q.find(model.items, 1)?.search).toBe('notFound');
    await model.choose(1, card('Berserk'), sources[0]);
    const item = q.find(model.items, 1)!;
    expect(item.candidate?.sourceName).toBe('First');
    expect(item.candidate?.chapters?.count).toBe(3);
    expect(model.ready).toHaveLength(1);
  });
});
