/**
 * The reader's scrubber: for a book the whole book (every chapter a stretch as wide as its words, with ticks between
 * chapters); for a web novel the open chapter. Pure, so the arithmetic is tested.
 */
export interface ScrubChapter {
  id: number;
  name: string;
}

export interface ScrubSegment extends ScrubChapter {
  /** 0..1 of the whole book where the chapter starts and ends. */
  start: number;
  end: number;
}

/** Lays chapters end to end by `weight(id)` (words; a chapter of unknown length gets `fallback`). */
export function segments(
  chapters: ScrubChapter[],
  weight: (id: number) => number | undefined,
  fallback: number,
): ScrubSegment[] {
  const w = chapters.map((c) => {
    const v = weight(c.id);
    return v !== undefined && v > 0 ? v : fallback;
  });
  const total = w.reduce((a, b) => a + b, 0) || 1;
  let at = 0;
  return chapters.map((c, i) => {
    const start = at / total;
    at += w[i]!;
    return { ...c, start, end: at / total };
  });
}

const clamp01 = (n: number) => Math.min(1, Math.max(0, n));

/** The whole-book position of `inChapter` (0..1) in chapter `id`; 0 when the chapter is not in the list. */
export function toBook(segs: ScrubSegment[], id: number, inChapter: number): number {
  const s = segs.find((x) => x.id === id);
  return s ? s.start + (s.end - s.start) * clamp01(inChapter) : 0;
}

/** The chapter at a whole-book position and the position inside it. */
export function fromBook(
  segs: ScrubSegment[],
  v: number,
): { segment: ScrubSegment; inChapter: number } | null {
  if (segs.length === 0) return null;
  const p = clamp01(v);
  const i = segs.findIndex((s, k) => p < s.end || k === segs.length - 1);
  const segment = segs[i]!;
  const span = segment.end - segment.start;
  return { segment, inChapter: span > 0 ? clamp01((p - segment.start) / span) : 0 };
}

/** Tick positions between chapters (not the ends), thinned so that none is closer than `min` to the last. */
export function ticks(segs: ScrubSegment[], min = 0.006): number[] {
  const out: number[] = [];
  for (const s of segs.slice(1))
    if (out.length === 0 || s.start - out[out.length - 1]! >= min) out.push(s.start);
  return out;
}
