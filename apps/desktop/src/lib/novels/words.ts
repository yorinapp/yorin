/**
 * Word counts the reader measured, per chapter id. The core stores none, so they live here (desktop only,
 * localStorage): the title page's "time left" uses them for chapters already opened and the assumed length for the rest.
 */
const KEY = 'yorin.novels.chapterWords';
const MAX = 20_000;

function read(): Record<string, number> {
  try {
    const raw = typeof localStorage === 'undefined' ? null : localStorage.getItem(KEY);
    const v = raw ? (JSON.parse(raw) as unknown) : null;
    return v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, number>) : {};
  } catch {
    return {};
  }
}

/** Remembers a chapter's measured words (the reader calls this when it opens one). */
export function rememberWords(chapterId: number, words: number) {
  if (!Number.isFinite(words) || words < 1) return;
  try {
    const all = read();
    if (all[chapterId] === words) return;
    delete all[chapterId];
    all[chapterId] = Math.round(words);
    const keys = Object.keys(all);
    for (const k of keys.slice(0, Math.max(0, keys.length - MAX))) delete all[k];
    localStorage.setItem(KEY, JSON.stringify(all));
  } catch {
    // Storage full or unavailable: the estimate is used.
  }
}

/** Measured words by chapter id, for the given chapters only. */
export function knownWords(chapterIds: number[]): Record<number, number> {
  const all = read();
  const out: Record<number, number> = {};
  for (const id of chapterIds) {
    const w = all[id];
    if (typeof w === 'number' && w > 0) out[id] = w;
  }
  return out;
}

const WPM_KEY = 'yorin.novels.wpm';

/** The reading pace the reader measured (words per minute, 50…1500), kept on this device to seed the next session; 0 = none. */
export function savedWpm(): number {
  try {
    const n = Number(typeof localStorage === 'undefined' ? 0 : localStorage.getItem(WPM_KEY));
    return Number.isFinite(n) && n >= 50 && n <= 1500 ? Math.round(n) : 0;
  } catch {
    return 0;
  }
}

export function rememberWpm(wpm: number) {
  if (!Number.isFinite(wpm) || wpm < 50 || wpm > 1500) return;
  try {
    localStorage.setItem(WPM_KEY, String(Math.round(wpm)));
  } catch {
    // Storage full or unavailable: the reader's default pace is used.
  }
}
