import { describe, expect, it } from 'vitest';
import { NavMemory } from './navMemory.svelte';

const u = (path: string) => {
  const [pathname = '', q] = path.split('?');
  return { pathname, search: q ? `?${q}` : '' };
};

describe('NavMemory', () => {
  it('keeps a title opened from Discover under Discover, through Settings and back', () => {
    const m = new NavMemory();
    m.visit(null, u('/discover'), 'movies');
    m.visit(u('/discover'), u('/title/movie/42'), 'movies');
    expect(m.sectionOf(u('/title/movie/42'))).toBe('discover');
    m.visit(u('/title/movie/42'), u('/settings/appearance'), 'movies');
    expect(m.target('discover', '/discover', 'settings', 'movies')).toBe('/title/movie/42');
  });

  it('goes to the first page when the section is already open', () => {
    const m = new NavMemory();
    m.visit(u('/discover'), u('/title/movie/42'), 'movies');
    expect(m.target('discover', '/discover', 'discover', 'movies')).toBe('/discover');
  });

  it('remembers per mode', () => {
    const m = new NavMemory();
    m.visit(u('/discover'), u('/title/movie/42'), 'movies');
    expect(m.target('discover', '/discover', 'home', 'manga')).toBe('/discover');
  });

  it('puts a title opened from Home under Library when it is in the library', () => {
    const m = new NavMemory();
    m.visit(u('/'), u('/title/anime/7'), 'anime');
    expect(m.sectionOf(u('/title/anime/7'))).toBe('home');
    m.claimForLibrary(u('/title/anime/7'), 'anime');
    expect(m.sectionOf(u('/title/anime/7'))).toBe('library');
    expect(m.target('library', '/library', 'home', 'anime')).toBe('/title/anime/7');
    expect(m.target('home', '/', 'library', 'anime')).toBe('/');
  });

  it('defaults a title with no origin to Library', () => {
    const m = new NavMemory();
    m.visit(null, u('/manga/3'), 'manga');
    expect(m.sectionOf(u('/manga/3'))).toBe('library');
  });
});
