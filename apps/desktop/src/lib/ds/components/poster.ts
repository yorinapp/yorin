/** What a placeholder is tinted for: a mode or a media kind. */
export type PosterKind =
  'manga' | 'anime' | 'tv' | 'movie' | 'movies' | 'novel' | 'novels' | 'person' | 'source';

/** Per-kind accents (iOS `MediaKind` colours); manga follows the theme accent. */
export const posterAccent: Record<PosterKind, string> = {
  manga: 'var(--color-primary)',
  anime: '#FF2D55',
  tv: '#AF52DE',
  movie: '#E5B045',
  movies: '#E5B045',
  novel: '#FFC27A',
  novels: '#FFC27A',
  person: 'var(--color-text-3)',
  source: 'var(--color-primary)',
};

export const posterIcon: Record<PosterKind, string> = {
  manga: 'manga',
  anime: 'anime',
  tv: 'movies',
  movie: 'film',
  movies: 'movies',
  novel: 'novels',
  novels: 'novels',
  person: 'user',
  source: 'puzzle',
};

/** Up to two initials from a title ("Sousou no Frieren" → "SF", "86" → "86"); empty without letters or digits. */
export function initials(title: string | null | undefined): string {
  const words = (title ?? '')
    .replace(/[([{].*?[)\]}]/g, ' ')
    .split(/[\s\-–—:·/_,!?]+/)
    .filter((w) => /[\p{L}\p{N}]/u.test(w));
  const skip = new Set(['the', 'a', 'an', 'no', 'of', 'wa', 'ga', 'to']);
  const main = words.filter((w) => !skip.has(w.toLowerCase()));
  const picked = main.length ? main : words;
  const first = picked[0];
  if (!first) return '';
  // Numbers read as themselves ("86"); CJK titles as one character.
  if (/^\p{N}+$/u.test(first)) return first.slice(0, 3);
  const lead = (w: string) => w.match(/[\p{L}\p{N}]/u)?.[0] ?? '';
  if (/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(lead(first)))
    return lead(first);
  return picked.slice(0, 2).map(lead).join('').toUpperCase();
}

/** True when a URL could be an image at all (empty strings and "null" never are). */
export function usableSrc(src: string | null | undefined): src is string {
  if (!src) return false;
  const s = src.trim();
  return s !== '' && s !== 'null' && s !== 'undefined';
}

/** A novel's generated cover shows its title in the book serif instead of initials. */
export const isNovelKind = (kind: PosterKind): boolean => kind === 'novel' || kind === 'novels';

/** A stable hue (0..359) from a title (FNV-1a), so a coverless novel keeps its colours everywhere. */
export function titleHue(title: string | null | undefined): number {
  let h = 0x811c9dc5;
  for (const ch of (title ?? '').trim().toLowerCase()) {
    h ^= ch.codePointAt(0)!;
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h % 360;
}

/** The title as it is set on a generated cover: single spaces, at most 70 characters. */
export function coverTitle(title: string | null | undefined): string {
  const t = (title ?? '').replace(/\s+/g, ' ').trim();
  return t.length <= 70 ? t : `${t.slice(0, 69).trimEnd()}…`;
}
