import type { MediaDetails, NextEpisode } from './types';

/** One row of the title page's About card. */
export interface InfoRow {
  label: string;
  value: string;
  icon: string;
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** `2023-09-29` → `Sep 29, 2023`; `2024-03` → `Mar 2024`; `2023` stays. */
export function isoDate(iso: string | null | undefined): string | null {
  if (!iso) return null;
  const [y, m, d] = iso.split('-').map((x) => Number(x));
  if (!y) return null;
  if (!m || !MONTHS[m - 1]) return String(y);
  if (!d) return `${MONTHS[m - 1]} ${y}`;
  return `${MONTHS[m - 1]} ${d}, ${y}`;
}

/** `Sep 29, 2023 – Mar 2024`, or the start alone (with ` – now` while it airs). */
export function airedRange(start: string | null, end: string | null, airing: boolean): string | null {
  const a = isoDate(start);
  const b = isoDate(end);
  if (a && b && a !== b) return `${a} – ${b}`;
  if (a && airing) return `${a} – now`;
  return a ?? b;
}

/** `24 min`, `2 h 28 min`. */
export function minutes(n: number | null | undefined): string | null {
  if (!n || n <= 0) return null;
  const h = Math.floor(n / 60);
  const m = Math.round(n % 60);
  return h ? (m ? `${h} h ${m} min` : `${h} h`) : `${m} min`;
}

/** `in 3 days`, `tomorrow`, `in 5 h`, `today`. */
export function untilText(atMs: number, now = Date.now()): string {
  const diff = atMs - now;
  if (diff <= 0) return 'now';
  const h = diff / 3_600_000;
  if (h < 1) return `in ${Math.max(1, Math.round(diff / 60_000))} min`;
  if (h < 24) return `in ${Math.round(h)} h`;
  const days = Math.round(h / 24);
  return days === 1 ? 'tomorrow' : `in ${days} days`;
}

/** `Episode 5` / `S2 · E3`, and when it airs: `Fri, Dec 12, 03:00 · in 3 days`. */
export function nextEpisodeText(
  next: NextEpisode,
  now = Date.now(),
): { title: string; when: string | null; relative: string | null } {
  const title =
    next.season != null && next.season > 0 ? `S${next.season} · E${next.number}` : `Episode ${next.number}`;
  if (next.atMs) {
    const at = new Date(next.atMs);
    const when = at.toLocaleString('en-US', {
      weekday: 'short',
      month: 'short',
      day: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    });
    return { title, when, relative: untilText(next.atMs, now) };
  }
  if (next.date) {
    const ms = Date.parse(`${next.date}T12:00:00`);
    return { title, when: isoDate(next.date), relative: Number.isNaN(ms) ? null : untilText(ms, now) };
  }
  return { title, when: null, relative: null };
}

/** The other titles worth showing: the ones that differ from the page title and from each other. */
export function otherTitles(d: MediaDetails): { label: string; value: string }[] {
  const i = d.info;
  const seen = new Set([d.title.trim().toLowerCase()]);
  const out: { label: string; value: string }[] = [];
  const add = (label: string, v: string | null | undefined) => {
    const t = v?.trim();
    if (!t || seen.has(t.toLowerCase())) return;
    seen.add(t.toLowerCase());
    out.push({ label, value: t });
  };
  add('English', i.englishTitle);
  add('Romaji', i.romajiTitle);
  add(d.kind === 'anime' ? 'Native' : 'Original', i.nativeTitle);
  for (const s of i.synonyms.slice(0, 3)) add('Also', s);
  return out;
}

/** Fact labels the card shows from `info` (or elsewhere on the page), so the source's copy isn't repeated. */
const COVERED: Record<string, (rows: InfoRow[], d: MediaDetails) => boolean> = {
  'Watching on': () => true,
  Status: () => true,
  Director: () => true,
  Writers: () => true,
  'IMDb rating': (_, d) => d.info.ratings.some((r) => r.source === 'IMDb') || d.rating?.source === 'IMDb',
};

const ALIAS: Record<string, string> = {
  Studios: 'Studio',
  'Episode length': 'Runtime',
};

/**
 * The About card's rows from the details: format, episodes, runtime, season, dates, studio, network, source
 * material, country, language, rating. The source's own facts fill in what `info` lacks (titles fetched before the
 * panel, servers).
 */
export function infoRows(d: MediaDetails, episodesOut: number): InfoRow[] {
  const i = d.info;
  const movie = d.kind === 'movie';
  const rows: InfoRow[] = [];
  const push = (label: string, value: string | null | undefined, icon: string) => {
    if (value) rows.push({ label, value, icon });
  };
  push('Format', i.format ?? (movie ? null : d.kind === 'tv' ? 'TV series' : null), 'tv');
  if (!movie) {
    const total = i.episodes;
    const episodes =
      total && episodesOut && episodesOut < total
        ? `${episodesOut} of ${total}`
        : total
          ? String(total)
          : episodesOut
            ? String(episodesOut)
            : null;
    push('Episodes', episodes, 'list');
    if (i.seasons && i.seasons > 1) push('Seasons', String(i.seasons), 'layers');
  }
  push(
    'Runtime',
    movie
      ? minutes(i.episodeMinutes ?? d.runtimeMinutes)
      : (() => {
          const m = minutes(i.episodeMinutes ?? d.runtimeMinutes);
          return m ? `${m} per episode` : null;
        })(),
    'clock',
  );
  push('Season', i.season, 'calendar');
  push(
    movie ? 'Released' : 'Aired',
    movie ? isoDate(i.startDate) : airedRange(i.startDate, i.endDate, d.status === 'Airing'),
    'calendar',
  );
  const studios = i.studios.length ? i.studios : d.studio ? [d.studio] : [];
  push(studios.length > 1 ? 'Studios' : 'Studio', studios.slice(0, 3).join(', '), 'film');
  push(i.networks.length > 1 ? 'Networks' : 'Network', i.networks.join(', '), 'tv');
  push('Source', i.sourceMaterial, 'book');
  push('Country', i.country, 'globe');
  push('Language', i.language, 'language');
  push('Rated', i.certification ?? d.certification, 'shield');
  push('Awards', i.awards, 'sparkles');

  const have = new Set(rows.map((r) => r.label));
  for (const f of d.facts) {
    const label = ALIAS[f.label] ?? f.label;
    if (COVERED[f.label]?.(rows, d)) continue;
    if (have.has(label) || (label === 'Studio' && have.has('Studios'))) continue;
    if ((label === 'Released' || label === 'Aired') && (have.has('Released') || have.has('Aired'))) continue;
    have.add(label);
    const value = /^\d{4}(-\d\d){0,2}$/.test(f.value) ? (isoDate(f.value) ?? f.value) : f.value;
    rows.push({ label, value, icon: 'info' });
  }
  return rows;
}

/** Every score once, the page's own rating first. */
export function ratingsOf(d: MediaDetails): { value: number; source: string }[] {
  const out = [...d.info.ratings];
  if (d.rating && !out.some((r) => r.source === d.rating!.source)) out.unshift(d.rating);
  return out.filter((r) => r.value > 0).slice(0, 4);
}

/** A site's short mark, its colour and the text colour on it, for the link pills. */
export function siteMark(label: string): { mark: string; color: string; ink: string } {
  const ink = label === 'IMDb' || label === 'TVDB' ? '#111' : '#fff';
  return { ...markOf(label), ink };
}

function markOf(label: string): { mark: string; color: string } {
  switch (label) {
    case 'AniList':
      return { mark: 'AL', color: '#02a9ff' };
    case 'MyAnimeList':
      return { mark: 'MAL', color: '#2e51a2' };
    case 'IMDb':
      return { mark: 'IMDb', color: '#f5c518' };
    case 'TMDB':
      return { mark: 'TMDB', color: '#01b4e4' };
    case 'Trakt':
      return { mark: 'TR', color: '#ed1c24' };
    case 'TVDB':
      return { mark: 'TVDB', color: '#6cd491' };
    case 'Kitsu':
      return { mark: 'KI', color: '#f75239' };
    case 'AniDB':
      return { mark: 'ADB', color: '#4a6fa5' };
    default:
      return { mark: label.slice(0, 2).toUpperCase(), color: 'var(--mode-accent)' };
  }
}
