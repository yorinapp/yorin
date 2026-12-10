/**
 * Source migration's pure logic, ported from the iOS app (`BrowseSearchLogic.swift`: `MigrationSourceOrder`,
 * `ChapterSummary`; `BatchMigration.swift`: `MigrationTitleMatch`). The database move itself is
 * `yorin_db::manga::migrate`.
 */
import type { SourceInfo } from '$lib/api/types';

// MARK: what a migration carries over

/** The bits of `migrateFlags`, as iOS `MigrationOptions` (and the Rust side). */
export const MIGRATE_CHAPTERS = 0b001;
export const MIGRATE_CATEGORIES = 0b010;
export const MIGRATE_TRACKING = 0b100;
export const MIGRATE_ALL = 0b111;

export function hasFlag(flags: number, flag: number): boolean {
  return (flags & flag) !== 0;
}

export function withFlag(flags: number, flag: number, on: boolean): number {
  return on ? flags | flag : flags & ~flag;
}

// MARK: chapter summary

/**
 * How many chapters a manga has and the newest chapter number, to compare a migration target with the current
 * entry. `latest` is the highest recognised number (null when none is known).
 */
export type ChapterSummary = { count: number; latest: number | null };

/** From chapter numbers as sources and the database store them (-1 = unknown). */
export function summaryOf(numbers: number[]): ChapterSummary {
  const known = numbers.filter((n) => n >= 0);
  return { count: numbers.length, latest: known.length ? Math.max(...known) : null };
}

export function formatNumber(n: number): string {
  return Math.round(n) === n ? String(Math.round(n)) : String(n);
}

export function summaryText(s: ChapterSummary): string {
  const chapters = s.count === 1 ? '1 chapter' : `${s.count} chapters`;
  return s.latest === null ? chapters : `${chapters} · latest ${formatNumber(s.latest)}`;
}

/** Whether `mine` has a newer chapter or more chapters than `other`. */
export function isAhead(mine: ChapterSummary, other: ChapterSummary): boolean {
  if (mine.latest !== null && other.latest !== null && mine.latest !== other.latest) {
    return mine.latest > other.latest;
  }
  return mine.count > other.count;
}

// MARK: source order

/** The sources migration searches and in what order. */
export type SourceEntry = { source: SourceInfo; enabled: boolean };

/** The saved form is "id/id/id"; anything that is not a whole number is dropped (J2K's format). */
export function parseOrder(saved: string): string[] {
  return saved.split('/').filter((p) => /^-?\d+$/.test(p));
}

/** The saved form of the enabled entries, in order. */
export function encodeOrder(entries: SourceEntry[]): string {
  return entries
    .filter((e) => e.enabled)
    .map((e) => e.source.id)
    .join('/');
}

const byLangThenName = (a: SourceInfo, b: SourceInfo) =>
  a.lang !== b.lang
    ? a.lang < b.lang
      ? -1
      : 1
    : a.name.localeCompare(b.name, undefined, { sensitivity: 'base' });

/**
 * Enabled sources first in the saved order, then the rest by language and name, as J2K lists them. With nothing
 * saved every source that is not `hidden` is enabled. Sources in other languages than `languages` (when given),
 * the manga's own source (`excluding`) and the Local source are left out.
 */
export function sourceEntries(opts: {
  sources: SourceInfo[];
  saved: string;
  hidden?: ReadonlySet<string>;
  languages?: ReadonlySet<string>;
  excluding?: string | null;
}): SourceEntry[] {
  const order = parseOrder(opts.saved);
  const hidden = opts.hidden ?? new Set<string>();
  const candidates = opts.sources
    .filter((s) => !s.isLocal && s.id !== opts.excluding && (!opts.languages || opts.languages.has(s.lang)))
    .sort(byLangThenName);
  const isEnabled = (s: SourceInfo) => (order.length === 0 ? !hidden.has(s.id) : order.includes(s.id));
  const rank = (s: SourceInfo) => {
    const i = order.indexOf(s.id);
    return i < 0 ? Number.MAX_SAFE_INTEGER : i;
  };
  // Stable: sources the saved list does not mention keep their place by language and name.
  const enabled = candidates
    .map((source, offset) => ({ source, offset }))
    .filter((x) => isEnabled(x.source))
    .sort((a, b) => rank(a.source) - rank(b.source) || a.offset - b.offset)
    .map((x) => x.source);
  const disabled = candidates.filter((s) => !isEnabled(s));
  return [
    ...enabled.map((source) => ({ source, enabled: true })),
    ...disabled.map((source) => ({ source, enabled: false })),
  ];
}

/** Enables exactly the sources `pick` takes and moves them to the top, as J2K's "Match …" does. */
export function matchEntries(entries: SourceEntry[], pick: (s: SourceInfo) => boolean): SourceEntry[] {
  const next = entries.map((e) => ({ ...e, enabled: pick(e.source) }));
  return [...next.filter((e) => e.enabled), ...next.filter((e) => !e.enabled)];
}

export function moveEntry(entries: SourceEntry[], from: number, to: number): SourceEntry[] {
  if (from === to || from < 0 || to < 0 || from >= entries.length || to >= entries.length) return entries;
  const next = [...entries];
  const [item] = next.splice(from, 1);
  if (item) next.splice(to, 0, item);
  return next;
}

// MARK: title match

/**
 * How a search result's title is compared with the series being migrated, after Mihon's `BaseSmartSearchEngine`:
 * normalised Levenshtein similarity on cleaned titles, with 0.4 as the lowest acceptable score.
 */
export const MATCH_THRESHOLD = 0.4;

/** Lowercased, text in brackets dropped, punctuation turned into spaces, spaces collapsed. */
export function cleanTitle(title: string): string {
  const lowered = title.toLowerCase();
  let depth = 0;
  let kept = '';
  for (const ch of lowered) {
    if ('([{<'.includes(ch)) depth += 1;
    else if (')]}>'.includes(ch)) depth = Math.max(0, depth - 1);
    else if (depth === 0) kept += ch;
  }
  // A title that is mostly brackets ("[Oneshot] (x)") keeps its text instead.
  const base = Array.from(kept.trim()).length <= 2 ? lowered : kept;
  const spaced = Array.from(base)
    .map((ch) => (/[\p{L}\p{N}]/u.test(ch) ? ch : ' '))
    .join('');
  return spaced.split(' ').filter(Boolean).join(' ');
}

function levenshtein(a: string[], b: string[]): number {
  if (a.length === 0) return b.length;
  if (b.length === 0) return a.length;
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  let cur = new Array<number>(b.length + 1).fill(0);
  for (let row = 0; row < a.length; row++) {
    cur[0] = row + 1;
    for (let col = 0; col < b.length; col++) {
      cur[col + 1] = Math.min(
        (prev[col + 1] ?? 0) + 1,
        (cur[col] ?? 0) + 1,
        (prev[col] ?? 0) + (a[row] === b[col] ? 0 : 1),
      );
    }
    [prev, cur] = [cur, prev];
  }
  return prev[b.length] ?? 0;
}

/** 1 for equal strings, 0 for nothing in common. */
export function similarity(a: string, b: string): number {
  const left = Array.from(a);
  const right = Array.from(b);
  const longest = Math.max(left.length, right.length);
  return longest === 0 ? 1 : 1 - levenshtein(left, right) / longest;
}

/** The score of a candidate title against the series' title: the better of the raw and cleaned comparisons. */
export function titleScore(title: string, candidate: string): number {
  const raw = similarity(title.toLowerCase(), candidate.toLowerCase());
  const cleaned = similarity(cleanTitle(title), cleanTitle(candidate));
  return Math.max(raw, cleaned);
}

/** The best-scoring candidate at or above the threshold; ties keep the source's order. */
export function bestMatch<T>(title: string, candidates: T[], titleOf: (t: T) => string): T | null {
  let best: { item: T; score: number } | null = null;
  for (const item of candidates) {
    const score = titleScore(title, titleOf(item));
    if (score >= MATCH_THRESHOLD && score > (best?.score ?? -1)) best = { item, score };
  }
  return best?.item ?? null;
}
