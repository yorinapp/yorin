import { describe, expect, it } from 'vitest';
import { groupUpdates, sectionChapters, startOfWeek } from './updateGrouping';

const at = (d: string) => new Date(d).getTime();
const u = (chapterId: number, mangaId: number, fetch: string, upload = chapterId) => ({
  chapterId,
  mangaId,
  dateFetch: at(fetch),
  dateUpload: upload,
});
const now = at('2026-12-09T12:00:00');
// Mon 7 Dec 2026 and Mon 30 Nov 2026 are week starts.
const items = [
  u(5, 1, '2026-12-09T10:00:00'),
  u(4, 1, '2026-12-09T09:00:00'),
  u(3, 2, '2026-12-09T08:00:00'),
  u(2, 1, '2026-12-07T08:00:00'),
  u(1, 1, '2026-12-03T08:00:00'),
];

describe('groupUpdates', () => {
  it('ByDay: one row per manga and fetch day, newest chapter first, rest folded', () => {
    const s = groupUpdates(items, 'ByDay', now, 1);
    expect(s[0]!.label).toBe('Today');
    expect(s).toHaveLength(3);
    expect(s[0]!.rows.map((r) => [r.head.chapterId, r.rest.map((c) => c.chapterId)])).toEqual([
      [5, [4]],
      [3, []],
    ]);
    expect(s[1]!.rows[0]!.head.chapterId).toBe(2);
  });

  it('ByWeek: one row per manga and week', () => {
    const s = groupUpdates(items, 'ByWeek', now, 1);
    const rows = s.flatMap((x) => x.rows);
    expect(rows.map((r) => [r.head.chapterId, r.rest.map((c) => c.chapterId)])).toEqual([
      [5, [4, 2]],
      [3, []],
      [1, []],
    ]);
    expect(startOfWeek(at('2026-12-09T12:00:00'))).toBe(at('2026-12-07T00:00:00'));
  });

  it('ByWeek starts on Sunday when the locale does', () => {
    // Sun 6 Dec starts the week: Mon 7 and Wed 9 group, as does Thu 3 alone (week of Sun 29 Nov).
    const rows = groupUpdates(items, 'ByWeek', now, 7).flatMap((x) => x.rows);
    expect(rows.map((r) => [r.head.chapterId, r.rest.map((c) => c.chapterId)])).toEqual([
      [5, [4, 2]],
      [3, []],
      [1, []],
    ]);
    const sat = [u(10, 1, '2026-12-05T10:00:00'), u(11, 1, '2026-12-06T10:00:00')];
    expect(groupUpdates(sat, 'ByWeek', now, 7).flatMap((x) => x.rows)).toHaveLength(2);
    expect(groupUpdates(sat, 'ByWeek', now, 1).flatMap((x) => x.rows)).toHaveLength(1);
    expect(startOfWeek(at('2026-12-09T12:00:00'), 7)).toBe(at('2026-12-06T00:00:00'));
  });

  it('BySeries: one row per manga, under the day of its latest fetch', () => {
    const s = groupUpdates(items, 'BySeries', now, 1);
    expect(s).toHaveLength(1);
    expect(s[0]!.rows.map((r) => [r.head.mangaId, r.rest.length])).toEqual([
      [1, 3],
      [2, 0],
    ]);
  });

  it('Never: every chapter its own row, newest fetch first', () => {
    const s = groupUpdates(items, 'Never', now, 1);
    const rows = s.flatMap((x) => x.rows);
    expect(rows.map((r) => r.head.chapterId)).toEqual([5, 4, 3, 2, 1]);
    expect(rows.every((r) => r.rest.length === 0)).toBe(true);
    expect(s).toHaveLength(3);
    expect(sectionChapters(s[0]!).map((c) => c.chapterId)).toEqual([5, 4, 3]);
  });

  it('is empty for no updates', () => {
    expect(groupUpdates([], 'ByDay', now)).toEqual([]);
  });
});
