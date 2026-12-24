import { balloonInterior, insideAt, intersect, sampleFill, type Rect, type Region } from './ink';
import { plainInside } from './tone';

const area = (r: Rect) => r.w * r.h;
const has = (r: Rect, x: number, y: number) => x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h;

/**
 * The core groups OCR lines by distance, so two balloons that touch become one group and the translation lands on the
 * seam. This tells the lines apart: lines near each other are checked for the closed balloon each sits in, and those in
 * different balloons get different group numbers. Lines whose balloons overlap by over half (of the smaller), or that
 * both have none, or have none and sit inside a group's balloon, stay together. `insideOf` finds a line's balloon.
 * Returns a group number per line (unique across the page).
 */
export function groupByBalloon(boxes: Rect[], insideOf: (i: number) => Rect | null): number[] {
  const n = boxes.length;
  const thick = (r: Rect) => Math.min(r.w, r.h);
  // Lines near each other: what the core would put in one group.
  const par = boxes.map((_, i) => i);
  const find = (x: number): number => (par[x] === x ? x : (par[x] = find(par[x]!)));
  for (let a = 0; a < n; a++)
    for (let b = a + 1; b < n; b++) {
      const A = boxes[a]!;
      const B = boxes[b]!;
      const dx = Math.max(A.x, B.x) - Math.min(A.x + A.w, B.x + B.w);
      const dy = Math.max(A.y, B.y) - Math.min(A.y + A.h, B.y + B.h);
      const t = 1.5 * Math.min(thick(A), thick(B));
      if (dx <= t && dy <= t) par[find(b)] = find(a);
    }
  const group = new Array<number>(n).fill(0);
  let next = 1;
  const comps = new Map<number, number[]>();
  for (let i = 0; i < n; i++) {
    const r = find(i);
    comps.set(r, [...(comps.get(r) ?? []), i]);
  }
  for (const idx of comps.values()) {
    if (idx.length === 1) {
      group[idx[0]!] = next++;
      continue;
    }
    const sub: { inside: Rect | null; lines: number[]; id: number }[] = [];
    for (const i of idx) {
      const box = boxes[i]!;
      const inside = insideOf(i);
      const cx = box.x + box.w / 2;
      const cy = box.y + box.h / 2;
      let hit = sub.find((g) => {
        if (g.inside && inside)
          return area(intersect(g.inside, inside)) > 0.5 * Math.min(area(g.inside), area(inside));
        if (!g.inside && !inside) return true;
        if (g.inside && !inside) return has(g.inside, cx, cy);
        return false;
      });
      if (!hit) {
        hit = { inside, lines: [], id: next++ };
        sub.push(hit);
      }
      hit.lines.push(i);
      group[i] = hit.id;
    }
    // Joined balloons (two lobes, one outline) share one inside, but their text is centred on different axes: cut
    // (top to bottom) where both edges jump the same way. Left-aligned narration keeps its left edge, never cut.
    for (const g of sub) {
      const sorted = [...g.lines].sort((p, q) => boxes[p]!.y - boxes[q]!.y);
      let id = g.id;
      sorted.forEach((i, k) => {
        if (k > 0) {
          const a = boxes[sorted[k - 1]!]!;
          const b = boxes[i]!;
          const limit = Math.max(a.w, b.w) * 0.15;
          const left = b.x - a.x;
          const right = b.x + b.w - (a.x + a.w);
          if ((left > limit && right > limit) || (left < -limit && right < -limit)) id = next++;
        }
        group[i] = id;
      });
    }
  }
  return group;
}

/**
 * The balloon (closed area of its colour) around a line, read from a window of the page: only when it is plain inside
 * (item 22: a flood in screentone or shading is not a balloon).
 */
export function lineBalloon(win: Region, box: Rect, obstacles: Rect[] = []): Rect | null {
  const inside = balloonInterior(win, box, sampleFill(win, box));
  if (!inside) return null;
  const L = Math.min(box.w, box.h);
  return plainInside(win, box, L, obstacles, inside.rect, (x, y) => insideAt(inside, x, y))
    ? inside.rect
    : null;
}
