import { describe, expect, it } from 'vitest';
import { resolveShot } from './showcase.ts';

const have = new Set([
  'android-library-manga',
  'android-library-movies',
  'android-manga',
  'android-movie',
  'android-reader-paged',
  'android-player',
  'desktop-home',
  'desktop-manga',
]);

describe('showcase shots', () => {
  it('finds an exact capture, through its old name too', () => {
    expect(resolveShot(have, 'android', 'manga', 'library')).toEqual({
      name: 'android-library-manga',
      exact: true,
      borrowed: null,
    });
    expect(resolveShot(have, 'android', 'manga', 'title')?.name).toBe('android-manga');
    expect(resolveShot(have, 'android', 'movies', 'read')?.name).toBe('android-player');
  });

  it('uses a sibling section before an unrelated one, and flags it as not exact', () => {
    const r = resolveShot(have, 'android', 'anime', 'library');
    expect(r?.name).toBe('android-library-movies');
    expect(r?.exact).toBe(false);
  });

  it('prefers the platform’s own capture the moment it exists', () => {
    const more = new Set([...have, 'ios-library-manga']);
    expect(resolveShot(more, 'iphone', 'manga', 'library')?.name).toBe('ios-library-manga');
    expect(resolveShot(have, 'iphone', 'manga', 'library')).toEqual({
      name: 'android-library-manga',
      exact: false,
      borrowed: 'android',
    });
  });

  it('returns null when nothing exists', () => {
    expect(resolveShot(new Set(), 'tv', 'manga', 'library')).toBeNull();
  });
});
