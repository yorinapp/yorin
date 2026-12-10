import { describe, expect, it } from 'vitest';
import fixture from '../../../../../contracts/fixtures/novels/details/fill-cases.json';
import covers from '../../../../../contracts/fixtures/novels/details/cover-cases.json';
import {
  mergeDetails,
  pickCover,
  type CoverMode,
  SHORT_DESCRIPTION,
  MAX_GENRES,
  starsOf,
  type EntryFields,
} from './details';
import type { NovelDetails } from './api';

describe('mergeDetails (contracts/fixtures/novels/details/fill-cases.json)', () => {
  it('uses the contract constants', () => {
    expect([SHORT_DESCRIPTION, MAX_GENRES]).toEqual([fixture.shortDescription, fixture.maxGenres]);
  });
  for (const c of fixture.cases) {
    it(c.name, () => {
      expect(mergeDetails(c.entry as EntryFields, c.details as NovelDetails | null)).toEqual(c.expected);
    });
  }
});

describe('starsOf', () => {
  it('rounds to the nearest half', () => {
    expect(starsOf(4.2)).toEqual({ full: 4, half: false });
    expect(starsOf(4.3)).toEqual({ full: 4, half: true });
    expect(starsOf(4.8)).toEqual({ full: 5, half: false });
    expect(starsOf(0)).toBeNull();
    expect(starsOf(null)).toBeNull();
  });
});

describe('pickCover (contracts/fixtures/novels/details/cover-cases.json)', () => {
  for (const c of covers.cases) {
    it(c.name, () => {
      expect(
        pickCover(c.mode as CoverMode, c.entry as 'ok' | 'missing' | 'failed', c.catalog as 'match'),
      ).toBe(c.shown);
    });
  }
});
