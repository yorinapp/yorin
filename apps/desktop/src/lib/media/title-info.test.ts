import { describe, expect, it } from 'vitest';
import {
  airedRange,
  infoRows,
  isoDate,
  nextEpisodeText,
  otherTitles,
  ratingsOf,
  untilText,
} from './title-info';
import type { MediaDetails, TitleInfo } from './types';

const info = (over: Partial<TitleInfo> = {}): TitleInfo => ({
  format: null,
  episodes: null,
  seasons: null,
  episodeMinutes: null,
  season: null,
  startDate: null,
  endDate: null,
  nextEpisode: null,
  sourceMaterial: null,
  country: null,
  language: null,
  nativeTitle: null,
  romajiTitle: null,
  englishTitle: null,
  synonyms: [],
  studios: [],
  networks: [],
  ratings: [],
  certification: null,
  tagline: null,
  awards: null,
  ...over,
});

const details = (over: Partial<MediaDetails> = {}): MediaDetails =>
  ({
    id: 1,
    kind: 'anime',
    title: 'Frieren: Beyond Journey’s End',
    status: 'Airing',
    studio: null,
    runtimeMinutes: null,
    certification: null,
    rating: null,
    facts: [],
    info: info(),
    ...over,
  }) as MediaDetails;

describe('title info', () => {
  it('formats partial dates and ranges', () => {
    expect(isoDate('2023-09-29')).toBe('Sep 29, 2023');
    expect(isoDate('2024-03')).toBe('Mar 2024');
    expect(isoDate('2023')).toBe('2023');
    expect(isoDate(null)).toBeNull();
    expect(airedRange('2023-09-29', '2024-03-22', false)).toBe('Sep 29, 2023 – Mar 22, 2024');
    expect(airedRange('2023-09-29', null, true)).toBe('Sep 29, 2023 – now');
  });

  it('says when the next episode airs', () => {
    const now = Date.UTC(2026, 11, 7, 12);
    expect(untilText(now + 3 * 86_400_000, now)).toBe('in 3 days');
    expect(untilText(now + 86_400_000, now)).toBe('tomorrow');
    expect(untilText(now + 5 * 3_600_000, now)).toBe('in 5 h');
    const n = nextEpisodeText({ number: 5, season: null, atMs: now + 2 * 86_400_000, date: null }, now);
    expect(n.title).toBe('Episode 5');
    expect(n.relative).toBe('in 2 days');
    expect(nextEpisodeText({ number: 3, season: 2, atMs: null, date: '2026-12-12' }, now).title).toBe(
      'S2 · E3',
    );
  });

  it('builds the About rows from info, then the facts it lacks', () => {
    const d = details({
      info: info({
        format: 'TV',
        episodes: 28,
        episodeMinutes: 24,
        season: 'Fall 2023',
        startDate: '2023-09-29',
        studios: ['Madhouse'],
        sourceMaterial: 'Manga',
        country: 'Japan',
      }),
      facts: [
        { label: 'Watching on', value: 'AniList' },
        { label: 'Studios', value: 'Madhouse' },
        { label: 'Episodes', value: '12' },
        { label: 'Video', value: '1080p' },
      ],
    });
    const rows = infoRows(d, 12);
    expect(rows.map((r) => r.label)).toEqual([
      'Format',
      'Episodes',
      'Runtime',
      'Season',
      'Aired',
      'Studio',
      'Source',
      'Country',
      'Video',
    ]);
    expect(rows.find((r) => r.label === 'Episodes')?.value).toBe('12 of 28');
    expect(rows.find((r) => r.label === 'Runtime')?.value).toBe('24 min per episode');
  });

  it('falls back to the facts of a title fetched before the panel', () => {
    const rows = infoRows(
      details({
        kind: 'movie',
        status: null,
        runtimeMinutes: 148,
        facts: [
          { label: 'Released', value: '2010-07-16' },
          { label: 'Country', value: 'USA' },
          { label: 'IMDb rating', value: '8.8' },
        ],
        rating: { value: 8.8, source: 'IMDb' },
      }),
      1,
    );
    expect(rows).toEqual([
      { label: 'Runtime', value: '2 h 28 min', icon: 'clock' },
      { label: 'Released', value: 'Jul 16, 2010', icon: 'info' },
      { label: 'Country', value: 'USA', icon: 'info' },
    ]);
  });

  it('lists other titles and ratings once', () => {
    const d = details({
      info: info({
        englishTitle: 'Frieren: Beyond Journey’s End',
        romajiTitle: 'Sousou no Frieren',
        nativeTitle: '葬送のフリーレン',
        synonyms: ['Sousou no Frieren', 'Frieren at the Funeral'],
        ratings: [{ value: 8.9, source: 'AniList' }],
      }),
      rating: { value: 8.5, source: 'IMDb' },
    });
    expect(otherTitles(d).map((t) => t.value)).toEqual([
      'Sousou no Frieren',
      '葬送のフリーレン',
      'Frieren at the Funeral',
    ]);
    expect(ratingsOf(d).map((r) => r.source)).toEqual(['IMDb', 'AniList']);
  });
});
