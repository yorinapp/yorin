import type { ContinueCard } from '$lib/ipc/bindings';

/** `23:41` / `1:12:05` from milliseconds. */
export function clock(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(s / 3600);
  const m = Math.floor(s / 60) % 60;
  const sec = s % 60;
  return h > 0
    ? `${h}:${String(m).padStart(2, '0')}:${String(sec).padStart(2, '0')}`
    : `${m}:${String(sec).padStart(2, '0')}`;
}

/** "2 h ago", "yesterday": how long since the other device wrote its record. */
export function since(ms: number): string {
  const min = Math.floor(ms / 60000);
  if (min < 1) return 'just now';
  if (min < 60) return `${min} min ago`;
  const h = Math.floor(min / 60);
  if (h < 24) return `${h} h ago`;
  const d = Math.floor(h / 24);
  return d < 2 ? 'yesterday' : `${d} days ago`;
}

const isMedia = (c: Pick<ContinueCard, 'kind'>) => c.kind === 'media';

/** The card's numbers: the generated type allows `null` for floats, which the backend never sends. */
const num = (v: number | null) => v ?? 0;

/**
 * Where the other device is at `elapsedMs` after the cards were read: a playing video runs on (capped at its
 * length), anything else stays put.
 */
export function positionAt(c: ContinueCard, elapsedMs: number): number {
  if (!c.playing || !isMedia(c)) return num(c.position);
  const running = num(c.position) + Math.max(0, elapsedMs);
  return num(c.length) > 0 ? Math.min(running, num(c.length)) : running;
}

/** The line over the title: "Watching now on iPhone", "iPad · 2 h ago". */
export function eyebrow(c: ContinueCard, elapsedMs: number): string {
  if (c.playing) return `${isMedia(c) ? 'Watching' : 'Reading'} now on ${c.deviceName}`;
  return `${c.deviceName} · ${since(num(c.now) - num(c.at) + elapsedMs)}`;
}

/** The line under the title: "S1 E4 · 23:41 of 24:10", "Ch. 42 · page 14 of 31", "Continue from 1:12:05". */
export function detail(c: ContinueCard, elapsedMs: number): string {
  const at = positionAt(c, elapsedMs);
  const unit = c.unitLabel && c.unitLabel !== 'Movie' ? c.unitLabel : '';
  const join = (...p: string[]) => p.filter(Boolean).join(' · ');
  if (isMedia(c)) {
    if (c.playing)
      return join(unit, num(c.length) > 0 ? `${clock(at)} of ${clock(num(c.length))}` : clock(at));
    return join(unit, `Continue from ${clock(at)}`);
  }
  const page = Math.round(num(c.position)) + 1;
  return join(
    unit,
    num(c.length) > 0 ? `page ${Math.min(page, num(c.length))} of ${num(c.length)}` : `page ${page}`,
  );
}

/** 0…1 for the bar; 0 when the length is unknown. */
export function fraction(c: ContinueCard, elapsedMs: number): number {
  if (num(c.length) <= 0) return 0;
  const value = isMedia(c) ? positionAt(c, elapsedMs) : Math.round(num(c.position)) + 1;
  return Math.max(0, Math.min(1, value / num(c.length)));
}

/** Which mode colour the bar takes. */
export function accent(c: ContinueCard): string {
  if (!isMedia(c)) return 'var(--mode-manga)';
  return c.unitLabel === 'Movie' ? 'var(--mode-movies)' : 'var(--mode-anime)';
}

/** The screen-reader name of a card. */
export function cardLabel(c: ContinueCard, elapsedMs: number): string {
  return `${c.title}. ${detail(c, elapsedMs)}. ${eyebrow(c, elapsedMs)}`;
}

/** Cards and hints show when signed in and "Show what my other devices are playing" is on (default on). */
export function showsContinueOn(active: boolean, status: { continueOnShow?: boolean } | null): boolean {
  return active && status?.continueOnShow !== false;
}
