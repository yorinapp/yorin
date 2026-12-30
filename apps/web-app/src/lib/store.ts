/** What this browser remembers: watch positions and choices. Storage can be off (private mode): then nothing is kept. */

export type Position = { at: number; length: number };

function read<T>(key: string): T | null {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch {
    return null;
  }
}

function write(key: string, value: unknown) {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    // Full or blocked: the position is simply not kept.
  }
}

export const position = (source: string, episode: string) =>
  read<Position>(`yorin.pos:${source}:${episode}`);
export const savePosition = (source: string, episode: string, value: Position) =>
  write(`yorin.pos:${source}:${episode}`, value);

export const watched = (p: Position | null) => !!p && p.length > 0 && p.at / p.length >= 0.85;

/** Where playback starts: nowhere near the start or the end. */
export const resumeAt = (p: Position | null) => (p && p.at > 10 && !watched(p) ? p.at : 0);

export const pref = (name: string) => read<string>(`yorin.pref:${name}`);
export const setPref = (name: string, value: string) => write(`yorin.pref:${name}`, value);

export function time(seconds: number): string {
  if (!Number.isFinite(seconds) || seconds < 0) return '0:00';
  const s = Math.floor(seconds);
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const two = (n: number) => String(n).padStart(2, '0');
  return h ? `${h}:${two(m)}:${two(s % 60)}` : `${m}:${two(s % 60)}`;
}
