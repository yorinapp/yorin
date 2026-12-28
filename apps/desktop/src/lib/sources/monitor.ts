/**
 * Source health, a port of iOS `SourceHealthMonitor` / `SourceHealthLogic` / `SourceHealthSchedule`: each source's recent
 * request outcomes, the status they add up to, and when the daily check is due. Pure rules; the runner
 * (`monitor.svelte.ts`) does the requests and keeps the records on this device.
 */
export type ErrorKind = 'network' | 'http' | 'cloudflare' | 'parse' | 'timeout' | 'other';
export type Operation = 'libraryUpdate' | 'browse' | 'details' | 'pages' | 'healthCheck';

export interface Outcome {
  /** Epoch ms. */
  date: number;
  operation: Operation;
  /** Absent for a success. */
  error?: ErrorKind;
  code?: number;
  message?: string;
}

export interface HealthRecord {
  outcomes: Outcome[];
  /** Epoch ms of the last success. */
  lastSuccess: number | null;
  /** The first failure since the last success. */
  failingSince: number | null;
}

export type CheckStatus = 'unknown' | 'healthy' | 'degraded' | 'failing' | 'needsCloudflare' | 'dead';

export const KEPT_OUTCOMES = 20;
export const DEAD_AFTER = 7 * 24 * 3600 * 1000;
export const FAILING_STREAK = 2;
export const CHECK_INTERVAL = 24 * 3600 * 1000;
/** Timers run a little early or late. */
export const CHECK_TOLERANCE = 15 * 60 * 1000;
/** How long one source's check may take. */
export const CHECK_TIMEOUT = 15_000;

const rank: Record<CheckStatus, number> = {
  healthy: 0,
  unknown: 1,
  degraded: 2,
  failing: 3,
  needsCloudflare: 4,
  dead: 5,
};

export const isProblem = (s: CheckStatus) =>
  s === 'degraded' || s === 'failing' || s === 'needsCloudflare' || s === 'dead';

export const emptyRecord = (): HealthRecord => ({ outcomes: [], lastSuccess: null, failingSince: null });

export function append(rec: HealthRecord | undefined, o: Outcome): HealthRecord {
  const r = rec ?? emptyRecord();
  const outcomes = [...r.outcomes, o].slice(-KEPT_OUTCOMES);
  if (!o.error)
    return { outcomes, lastSuccess: Math.max(r.lastSuccess ?? o.date, o.date), failingSince: null };
  return { outcomes, lastSuccess: r.lastSuccess, failingSince: r.failingSince ?? o.date };
}

/** Sorts an error into a kind. A cancelled request says nothing about the source: null. */
export function classify(e: unknown): { kind: ErrorKind; code?: number; message: string } | null {
  if (e instanceof DOMException && e.name === 'AbortError') return null;
  const tagged = typeof e === 'object' && e !== null ? (e as { kind?: string; message?: unknown }) : {};
  const message =
    typeof tagged.message === 'string' ? tagged.message : e instanceof Error ? e.message : String(e);
  switch (tagged.kind) {
    case 'Challenge':
    case 'Blocked':
      return { kind: 'cloudflare', message };
    case 'Timeout':
      return { kind: 'timeout', message };
    case 'Network':
      return { kind: 'network', message };
    case 'Source':
      return { kind: 'parse', message };
  }
  const text = message.toLowerCase();
  const http = /\bhttp (\d{3})\b/.exec(text) ?? /\bstatus (\d{3})\b/.exec(text);
  if (http) return { kind: 'http', code: Number(http[1]), message };
  if (text.includes('cloudflare')) return { kind: 'cloudflare', message };
  if (text.includes('timed out') || text.includes('took too long')) return { kind: 'timeout', message };
  return { kind: 'other', message };
}

export const errorTitle = (kind: ErrorKind, code?: number): string =>
  ({
    network: 'Network error',
    http: `HTTP ${code ?? ''}`.trim(),
    cloudflare: 'Cloudflare check',
    parse: 'Parse or script error',
    timeout: 'Timed out',
    other: 'Error',
  })[kind];

export const operationTitle = (o: Operation): string =>
  ({
    libraryUpdate: 'Library update',
    browse: 'Browsing',
    details: 'Details',
    pages: 'Pages',
    healthCheck: 'Health check',
  })[o];

/**
 * - last request hit a Cloudflare check: needs a check (the user can fix it);
 * - failing in a row since more than a week ago: dead;
 * - two or more failures in a row: failing;
 * - the last failed, or a third of the recent ten did: degraded;
 * - otherwise healthy (unknown without outcomes).
 */
export function statusOf(rec: HealthRecord | undefined, now: number = Date.now()): CheckStatus {
  const outcomes = rec ? withoutOutdatedChecks(rec.outcomes) : [];
  const last = outcomes[outcomes.length - 1];
  if (!rec || !last) return 'unknown';
  if (last.error === 'cloudflare') return 'needsCloudflare';
  let streak = 0;
  for (let i = outcomes.length - 1; i >= 0 && outcomes[i]!.error; i--) streak++;
  if (streak >= FAILING_STREAK)
    return rec.failingSince !== null && now - rec.failingSince > DEAD_AFTER ? 'dead' : 'failing';
  if (streak === 1) return 'degraded';
  const recent = outcomes.slice(-10);
  const failures = recent.filter((o) => o.error).length;
  return failures * 3 >= recent.length && failures > 0 ? 'degraded' : 'healthy';
}

/**
 * A health check loads one stored series, which says little about the site: a failed check followed by a real
 * request that worked (browsing, an update, reading) is outdated, so it no longer counts against the source.
 */
function withoutOutdatedChecks(outcomes: Outcome[]): Outcome[] {
  let lastRealSuccess = -Infinity;
  for (const o of outcomes) if (!o.error && o.operation !== 'healthCheck') lastRealSuccess = o.date;
  return outcomes.filter((o) => !(o.error && o.operation === 'healthCheck' && o.date <= lastRealSuccess));
}

/** Whether `e` says the one series asked for is gone (404, 410), not that the site is down. */
export function isSeriesGone(e: unknown): boolean {
  const c = classify(e);
  return c?.kind === 'http' && (c.code === 404 || c.code === 410);
}

export const statusLabel = (s: CheckStatus): string =>
  ({
    healthy: 'Working',
    unknown: 'Not checked yet',
    degraded: 'Slow or flaky lately',
    failing: "Isn't loading",
    needsCloudflare: 'Needs a check in the browser',
    dead: 'Has been failing for a week',
  })[s];

/** "HTTP 503 · Library update" */
export function errorSummary(rec: HealthRecord | undefined): string | null {
  const f = [...(rec?.outcomes ?? [])].reverse().find((o) => o.error);
  return f?.error ? `${errorTitle(f.error, f.code)} · ${operationTitle(f.operation)}` : null;
}

/** A source newly needing attention, or one getting worse in a way that asks for something different. */
export const shouldAlert = (from: CheckStatus, to: CheckStatus): boolean =>
  isProblem(to) && to !== from && (!isProblem(from) || to === 'dead' || to === 'needsCloudflare');

/** The daily check: at most once a day, when it is on. */
export function isDue(enabled: boolean, lastRun: number | null, now: number = Date.now()): boolean {
  if (!enabled) return false;
  if (lastRun === null) return true;
  return now - lastRun >= CHECK_INTERVAL - CHECK_TOLERANCE;
}

/** Which library series a source's check loads: they take turns, by `turn`. */
export function pickSeries<T extends { id: number }>(candidates: T[], turn: number): T | null {
  if (!candidates.length) return null;
  const ordered = [...candidates].sort((a, b) => a.id - b.id);
  return ordered[((turn % ordered.length) + ordered.length) % ordered.length]!;
}

/** Network gate: never offline, never on a metered or data-saving connection. */
export function networkAllows(nav: {
  onLine?: boolean;
  connection?: { saveData?: boolean; type?: string };
}): boolean {
  if (nav.onLine === false) return false;
  const c = nav.connection;
  return !(c?.saveData || c?.type === 'cellular');
}

/** Worst first, then by name. */
export function sortWorstFirst<T extends { name: string; record?: HealthRecord }>(
  rows: T[],
  now = Date.now(),
): T[] {
  return [...rows].sort(
    (a, b) =>
      rank[statusOf(b.record, now)] - rank[statusOf(a.record, now)] ||
      a.name.localeCompare(b.name, undefined, { sensitivity: 'base' }),
  );
}

/** "3 days ago" style, coarse. */
export function ago(then: number, now: number): string {
  const s = Math.max(0, Math.round((now - then) / 1000));
  if (s < 60) return 'just now';
  const m = Math.round(s / 60);
  if (m < 60) return `${m} min ago`;
  const h = Math.round(m / 60);
  if (h < 48) return `${h} h ago`;
  return `${Math.round(h / 24)} days ago`;
}
