/**
 * Pure player rules ported from iOS MediaCore (`SkipLogic.swift`, `WatchProgressPolicy.swift`), checked against the
 * shared `contracts/fixtures/logic-cases.json` like iOS, Android and the Rust core.
 */

export type SkipType = 'op' | 'ed' | 'mixed-op' | 'mixed-ed' | 'recap';
export type Segment = { type: SkipType; startMs: number; endMs: number };
export type SkipToggles = { op: boolean; ed: boolean; recap: boolean };

/** The last second of a segment is left alone: skipping there saves nothing. */
export const TAIL_MARGIN_MS = 1000;

/**
 * Maps a provider's type string. Recap first; `mixed-op` is an opening even though "mixed" contains "ed". The
 * core's `intro`/`outro` names (and `mixed-intro`/`mixed-outro`) map the same way. Unknown types give null.
 */
export function classify(raw: string): SkipType | null {
  const t = raw.trim().toLowerCase();
  if (t === 'recap') return 'recap';
  if (t.startsWith('mixed')) return t.endsWith('-ed') || t.endsWith('-outro') ? 'mixed-ed' : 'mixed-op';
  if (['op', 'opening', 'intro'].includes(t)) return 'op';
  if (['ed', 'ending', 'outro', 'credits'].includes(t)) return 'ed';
  return null;
}

export const isEnding = (t: SkipType) => t === 'ed' || t === 'mixed-ed';

export function skipLabel(t: SkipType): string {
  if (t === 'recap') return 'Skip Recap';
  return isEnding(t) ? 'Skip Ending' : 'Skip Opening';
}

export function isEnabled(t: SkipType, toggles: SkipToggles): boolean {
  if (t === 'recap') return toggles.recap;
  return isEnding(t) ? toggles.ed : toggles.op;
}

export const covers = (s: Segment, positionMs: number) =>
  positionMs >= s.startMs && positionMs < s.endMs - TAIL_MARGIN_MS;

/** The segment to auto-skip now (each start fires once per episode; nothing while a resume is pending). */
export function autoSkipAt(
  positionMs: number,
  segments: Segment[],
  toggles: SkipToggles,
  fired: Set<number>,
  resumePending: boolean,
): Segment | null {
  if (resumePending) return null;
  return (
    segments.find((s) => isEnabled(s.type, toggles) && !fired.has(s.startMs) && covers(s, positionMs)) ?? null
  );
}

/** The segment whose "Skip …" pill shows: one covering the position that is not about to be auto-skipped. */
export function pillSegment(
  positionMs: number,
  segments: Segment[],
  toggles: SkipToggles,
  fired: Set<number>,
  resumePending: boolean,
): Segment | null {
  const auto = autoSkipAt(positionMs, segments, toggles, fired, resumePending);
  return segments.find((s) => s !== auto && covers(s, positionMs)) ?? null;
}

/** Drops empty/out-of-range segments, clamps into [0, duration] and sorts by start (stable). */
export function sanitize(segments: Segment[], durationMs: number): Segment[] {
  const out: Segment[] = [];
  for (const s of segments) {
    const c = { ...s, startMs: Math.max(0, s.startMs) };
    if (durationMs > 0) {
      if (c.startMs >= durationMs) continue;
      c.endMs = Math.min(c.endMs, durationMs);
    }
    if (c.endMs > c.startMs) out.push(c);
  }
  return out
    .map((s, i) => [s, i] as const)
    .sort((a, b) => a[0].startMs - b[0].startMs || a[1] - b[1])
    .map((x) => x[0]);
}

// ── WatchProgressPolicy ──

export const WATCHED_THRESHOLD = 0.9;
export const ENDING_COUNTS_FROM = 0.7;
export const RESUME_FLOOR_MS = 30_000;

/** Jump guard: rejects negatives, positions past the end (+5 s), and big unexplained forward jumps. */
export function shouldPersist(
  positionMs: number,
  lastGoodMs: number,
  elapsedMs: number,
  durationMs: number,
  userSeeked: boolean,
): boolean {
  if (positionMs < 0) return false;
  if (durationMs > 0 && positionMs > durationMs + 5000) return false;
  if (!userSeeked && positionMs - lastGoodMs > Math.max(0, elapsedMs) * 4 + 10_000) return false;
  return true;
}

/** Watched at `threshold` of the runtime, or once an ending that starts at ≥ 70 % is reached. */
export function isWatched(
  positionMs: number,
  durationMs: number,
  endingStartMs: number | null = null,
  threshold = WATCHED_THRESHOLD,
): boolean {
  if (durationMs <= 0) return false;
  if (
    endingStartMs != null &&
    endingStartMs >= durationMs * ENDING_COUNTS_FROM &&
    positionMs >= endingStartMs
  )
    return true;
  return positionMs >= durationMs * threshold;
}

export function resumePosition(
  savedMs: number,
  durationMs: number,
  endingStartMs: number | null = null,
  threshold = WATCHED_THRESHOLD,
): number {
  if (savedMs <= RESUME_FLOOR_MS) return 0;
  return isWatched(savedMs, durationMs, endingStartMs, threshold) ? 0 : savedMs;
}

/** The start of the first ending segment (for the watched rule and the up-next pill). */
export function endingStart(segments: Segment[]): number | null {
  return segments.find((s) => isEnding(s.type))?.startMs ?? null;
}

// ── NextEpisodeRule ──

export type EpisodeCandidate = { id: string; number: number; playable: boolean; filler: boolean };

/** The next playable episode by number; with `skipFiller`, filler is passed over unless only filler remains. */
export function nextEpisode(
  currentId: string,
  episodes: EpisodeCandidate[],
  skipFiller: boolean,
): EpisodeCandidate | null {
  const ordered = episodes
    .map((e, i) => [e, i] as const)
    .sort((a, b) => a[0].number - b[0].number || a[1] - b[1])
    .map((x) => x[0]);
  const index = ordered.findIndex((e) => e.id === currentId);
  if (index < 0) return null;
  const following = ordered.slice(index + 1).filter((e) => e.playable);
  if (skipFiller) {
    const canon = following.find((e) => !e.filler);
    if (canon) return canon;
  }
  return following[0] ?? null;
}

/**
 * An episode's place in the whole show for "Up next": season first, then number (the same key the core builds in
 * `media_play`: `max(season, 0) × 10 000 + number`). Specials (season 0) sort before season 1, so a regular episode
 * is never followed by a special; while watching specials, the next special comes next, then S1·E1.
 */
export const episodeOrder = (season: number | null, number: number) =>
  Math.max(season ?? 0, 0) * 10_000 + number;

/** Up next for a show with seasons: the following episode in the same season, then the first of the next one. */
export function nextInShow(
  currentId: string,
  episodes: { id: string; season: number | null; number: number; playable?: boolean; filler?: boolean }[],
  skipFiller = false,
): string | null {
  return (
    nextEpisode(
      currentId,
      episodes.map((e) => ({
        id: e.id,
        number: episodeOrder(e.season, e.number),
        playable: e.playable ?? true,
        filler: e.filler ?? false,
      })),
      skipFiller,
    )?.id ?? null
  );
}

/**
 * The player's side of progress writes (iOS `PlayerModel.checkWatched` + `persistProgress`):
 *
 * - **watched** is decided only from engine ticks (`check`, a real position, never an extrapolated one) and only with
 *   a known runtime; the writes carry the mark and the store marks the episode seen only with it.
 * - **the jump guard** (`accept`) drops a write whose position jumped forward further than the time since the last
 *   good write explains, unless the user (or a resume, auto-skip or hand-over) seeked there.
 */
export class WatchProgress {
  watched = false;
  #lastGoodMs = 0;
  #lastGoodAt = 0;
  #userSeeked = false;

  /** A new episode or stream, starting at `startMs` (a resume or hand-over counts as a seek). */
  reset(startMs: number, nowMs: number, seeked = startMs > 0) {
    this.watched = false;
    this.#lastGoodMs = Math.max(0, startMs);
    this.#lastGoodAt = nowMs;
    this.#userSeeked = seeked;
  }

  /** The position moved on purpose (a user seek, an auto-skip, Skip). */
  seeked() {
    this.#userSeeked = true;
  }

  /** At an engine tick: true once, when the watched line is crossed. */
  check(positionMs: number, durationMs: number, endingStartMs: number | null): boolean {
    if (this.watched || !Number.isFinite(positionMs) || !(durationMs > 0) || !Number.isFinite(durationMs))
      return false;
    if (!isWatched(positionMs, durationMs, endingStartMs)) return false;
    this.watched = true;
    return true;
  }

  /** Whether a write of `positionMs` goes out now; records it as the last good one when it does. */
  accept(positionMs: number, durationMs: number, nowMs: number): boolean {
    if (!Number.isFinite(positionMs) || !(durationMs > 0) || !Number.isFinite(durationMs)) return false;
    const elapsed = nowMs - this.#lastGoodAt;
    if (!shouldPersist(positionMs, this.#lastGoodMs, elapsed, durationMs, this.#userSeeked)) return false;
    this.#lastGoodMs = positionMs;
    this.#lastGoodAt = nowMs;
    this.#userSeeked = false;
    return true;
  }
}

/**
 * When progress is written (iOS `ProgressWriteThrottle`): every 10 s of playback, and right away on pause, seek,
 * close, episode change and the watched threshold.
 */
export class ProgressThrottle {
  #lastWrite = 0;
  constructor(private intervalMs = 10_000) {}
  due(nowMs: number): boolean {
    if (nowMs - this.#lastWrite < this.intervalMs) return false;
    this.#lastWrite = nowMs;
    return true;
  }
  mark(nowMs: number) {
    this.#lastWrite = nowMs;
  }
}

type Failover = {
  id: string;
  providerId: string;
  rank: number;
  blocked: string | null;
  p2p: boolean;
  /** The torrent behind it (add-on torrents, TorBox); a failed file fails the same way from the same provider. */
  infoHash?: string | null;
  fileIdx?: number | null;
  /** A debrid stream the service doesn't hold yet: never failed over to. */
  uncachedDebrid?: boolean;
  /** Other providers go by kind: extension sources, then add-on streams, then torrents. */
  sourceKind?: 'extension' | 'addon' | 'torrent';
};

const KIND_ORDER = { extension: 0, addon: 1, torrent: 2 } as const;

/** A torrent is P2P; a `source:` provider is an installed extension (Aniyomi, CloudStream, …); the rest are add-ons. */
const kindOf = (a: Pick<Failover, 'p2p' | 'providerId' | 'sourceKind'>) =>
  a.sourceKind ?? (a.p2p ? 'torrent' : a.providerId.startsWith('source:') ? 'extension' : 'addon');

/** A stream already tried: by id, and by torrent file for the same-provider rule. */
export type TriedStream = Pick<Failover, 'providerId' | 'infoHash' | 'fileIdx'>;

const sameTorrentFile = (a: TriedStream, b: TriedStream) =>
  !!a.infoHash &&
  !!b.infoHash &&
  a.providerId === b.providerId &&
  a.infoHash.toLowerCase() === b.infoHash.toLowerCase() &&
  (a.fileIdx ?? null) === (b.fileIdx ?? null);

/**
 * The streams automatic failover tries after `failed`, in order: first the rest of the same provider (the title's
 * chosen source), best ranked first, then the other providers by kind (extension sources, add-on streams, torrents last), each by rank. Streams already tried, blocked ones, uncached
 * debrid, a stream with the same torrent file as one already tried from the same provider (it would fail the same
 * way) and (after a torrent failed, `noP2P`) other torrents are left out. iOS `FailoverOrder`,
 * `contracts/fixtures/playback/failover.json`. `triedStreams` are the tried ones' torrent facts (the failed stream
 * counts as tried).
 */
export function failoverOrder<T extends Failover>(
  failed: Pick<Failover, 'providerId'> & Partial<Pick<Failover, 'infoHash' | 'fileIdx'>>,
  alternatives: T[],
  tried: ReadonlySet<string>,
  noP2P = false,
  triedStreams: readonly TriedStream[] = [],
): T[] {
  const already: TriedStream[] = [failed, ...triedStreams];
  const usable = alternatives
    .filter(
      (a) =>
        !tried.has(a.id) &&
        !a.blocked &&
        !a.uncachedDebrid &&
        !(noP2P && a.p2p) &&
        !already.some((t) => sameTorrentFile(t, a)),
    )
    .sort((a, b) => a.rank - b.rank);
  const same = usable.filter((a) => a.providerId === failed.providerId);
  const others = usable
    .filter((a) => a.providerId !== failed.providerId)
    .map((a, i) => [a, i] as const)
    .sort((x, y) => KIND_ORDER[kindOf(x[0])] - KIND_ORDER[kindOf(y[0])] || x[1] - y[1])
    .map((x) => x[0]);
  return [...same, ...others];
}

// ── PlaybackPolicy (docs/streaming-reliability.md, "Playback errors"; fixture playback/error-policy.json) ──

export type FailureKind = 'network' | 'timeout' | 'reset' | 'http' | 'decoder' | 'unsupported';
export type PolicyAction = 'retry' | 'rebuild' | 'switchEngine' | 'refreshLink' | 'failover';

export const MAX_RETRIES = 2;
export const RETRY_DELAY_MS = 1500;
export const NO_GROWTH_LIMIT_MS = 20_000;
export const START_CAP_MS = 60_000;
export const LONG_START_CAP_MS = 90_000;
export const LARGE_FILE_BYTES = 15 * 1_073_741_824;
export const STALL_SEEK_AHEAD_MS = 500;

export type Failure = {
  kind: FailureKind;
  status: number | null;
  phase: 'starting' | 'playing';
  /** Transient retries already made for this stream. */
  retriesUsed: number;
  engineSwitchAvailable: boolean;
  urlHasExpiringCredentials: boolean;
  /** The link was refreshed from the add-on once already. */
  linkRefreshed: boolean;
};

/** Permanent: decoder and unsupported-format errors, HTTP 4xx but 408 and 429. The rest is transient. */
export function isPermanent(kind: FailureKind, status: number | null): boolean {
  if (kind === 'decoder' || kind === 'unsupported') return true;
  if (kind === 'http')
    return status != null && status >= 400 && status < 500 && status !== 408 && status !== 429;
  return false;
}

/** A signed, expiring link: a query parameter named token, sig, signature, expires, exp or X-Amz-* (any case). */
export function hasExpiringCredentials(url: string): boolean {
  const q = url.split('#')[0]!.split('?')[1];
  if (q == null) return false;
  return q.split('&').some((part) => {
    const name = part.split('=')[0]!.toLowerCase();
    return ['token', 'sig', 'signature', 'expires', 'exp'].includes(name) || name.startsWith('x-amz-');
  });
}

export function decidePlayback(f: Failure): {
  action: PolicyAction;
  delayMs: number;
  recordMirrorFailure: boolean;
} {
  const failover = { action: 'failover' as const, delayMs: 0, recordMirrorFailure: true };
  const now = (action: PolicyAction) => ({ action, delayMs: 0, recordMirrorFailure: false });
  if (!isPermanent(f.kind, f.status)) {
    if (f.retriesUsed < MAX_RETRIES)
      return {
        action: f.retriesUsed === 0 ? 'retry' : 'rebuild',
        delayMs: RETRY_DELAY_MS,
        recordMirrorFailure: false,
      };
    return failover;
  }
  const status = f.kind === 'http' ? f.status : null;
  if ((status === 403 || status === 410) && f.urlHasExpiringCredentials && !f.linkRefreshed)
    return now('refreshLink');
  // A 404 or 410 means the file is gone: another engine can't help.
  if (f.phase === 'starting' && f.engineSwitchAvailable && status !== 404 && status !== 410)
    return now('switchEngine');
  return failover;
}

/**
 * What an engine's error text says: an HTTP status ("HTTP error 403", "(HTTP 404)", hls.js `response 410`), a timeout,
 * a reset, a decoder or unsupported-format error; anything else (mpv's bare "loading failed", no text) is a network
 * error, which is transient.
 */
export function classifyEngineError(text: string | null | undefined): {
  kind: FailureKind;
  status: number | null;
} {
  const t = (text ?? '').toLowerCase();
  const http = /\b(?:http(?: error)?|status(?: code)?|response|code)\D{0,3}([1-5]\d\d)\b/.exec(t);
  if (http) return { kind: 'http', status: Number(http[1]) };
  if (/\b(403|404|410|401|426)\b.*(forbidden|not found|gone|unauthori|upgrade)/.test(t))
    return { kind: 'http', status: Number(/\b(403|404|410|401|426)\b/.exec(t)![1]) };
  if (/time(?:d)? ?out|etimedout/.test(t)) return { kind: 'timeout', status: null };
  if (/reset|broken pipe|connection (?:closed|aborted)|econnreset|eof/.test(t))
    return { kind: 'reset', status: null };
  if (/unsupported|unrecognized file format|no decoder|not supported|demuxer/.test(t))
    return { kind: 'unsupported', status: null };
  if (/decode|decoder|codec|media_err|corrupt|fragparsing/.test(t)) return { kind: 'decoder', status: null };
  return { kind: 'network', status: null };
}

/** MPEG-TS: the container says so or the URL path ends in `.ts`. */
export function isMpegTs(url: string, container?: string | null): boolean {
  if (container === 'mpegts') return true;
  return url.split('#')[0]!.split('?')[0]!.toLowerCase().endsWith('.ts');
}

/** How long a start may take: 90 s for MPEG-TS, files of 15 GiB or more and 4K remuxes, else 60 s. */
export function startCapMs(
  url: string,
  container: string | null,
  sizeBytes: number | null,
  height: number | null,
  remux: boolean,
): number {
  const long =
    isMpegTs(url, container) || (sizeBytes ?? 0) >= LARGE_FILE_BYTES || ((height ?? 0) >= 2160 && remux);
  return long ? LONG_START_CAP_MS : START_CAP_MS;
}

/** The start watchdog: fail after 20 s without buffer growth or at the cap. */
export const startTimedOut = (elapsedMs: number, sinceGrowthMs: number, capMs: number) =>
  sinceGrowthMs >= NO_GROWTH_LIMIT_MS || elapsedMs >= capMs;

export type StallAction = 'seekPastBuffer' | 'rebuild' | 'failover';

/** A stall during playback: seek just past the buffered edge, then rebuild once at the same position, then fail over. */
export function stallPolicy(
  stallsHandled: number,
  positionMs: number,
  bufferedEndMs: number,
): { action: StallAction; seekToMs: number | null } {
  if (stallsHandled === 0)
    return { action: 'seekPastBuffer', seekToMs: Math.max(positionMs, bufferedEndMs) + STALL_SEEK_AHEAD_MS };
  if (stallsHandled === 1) return { action: 'rebuild', seekToMs: positionMs };
  return { action: 'failover', seekToMs: null };
}

// Continue's source (contracts/fixtures/playback/resume-source.json): the same rule on every app.

/** Metadata providers give titles, art and episode lists, never streams. */
const METADATA_PROVIDERS = new Set([
  'anilist',
  'myanimelist',
  'mal',
  'tmdb',
  'themoviedb',
  'trakt',
  'simkl',
  'kitsu',
  'cinemeta',
]);

/** A source name whose provider (the part before the first " · ") is a metadata provider, never a stream source. */
export function isMetadataOnly(name: string | null | undefined): boolean {
  const provider = (name ?? '')
    .split(' · ')[0]!
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]/g, '');
  return METADATA_PROVIDERS.has(provider);
}

export type ResumeDecision =
  { action: 'playFrom'; source: string } | { action: 'ask' } | { action: 'playBest' };

/**
 * The source a Continue plays from: the first of `played` (stream memory or history) and `picked` (the add-on picked in
 * Where to watch) that is not blank and not metadata-only. With none: a metadata-only `origin` asks (the source
 * picker, never an error); any other origin plays its own source.
 */
export function resumeSource(input: {
  origin: string | null | undefined;
  played?: string | null;
  picked?: string | null;
}): ResumeDecision {
  for (const s of [input.played, input.picked]) {
    if (s && s.trim() !== '' && !isMetadataOnly(s)) return { action: 'playFrom', source: s };
  }
  return isMetadataOnly(input.origin) ? { action: 'ask' } : { action: 'playBest' };
}
