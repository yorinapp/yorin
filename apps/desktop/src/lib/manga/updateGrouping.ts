import { dayLabel, startOfDay } from './format';

/** Settings › Updates › Group chapters (pref `group_chapters_updates_type` on iOS and Android). */
export type UpdatesGrouping = 'BySeries' | 'ByWeek' | 'ByDay' | 'Never';
export const updatesGroupings: UpdatesGrouping[] = ['BySeries', 'ByWeek', 'ByDay', 'Never'];
export const updatesGroupingLabels: Record<UpdatesGrouping, string> = {
  BySeries: 'By series',
  ByWeek: 'By week',
  ByDay: 'By day',
  Never: 'Never',
};
export const isUpdatesGrouping = (v: unknown): v is UpdatesGrouping =>
  typeof v === 'string' && (updatesGroupings as string[]).includes(v);

/** The fields of an update the grouping needs. */
export interface GroupableUpdate {
  chapterId: number;
  mangaId: number;
  dateFetch: number;
  dateUpload: number;
}

/** One row: the newest chapter, with the other chapters of its group (newest first) under it ("and N more"). */
export type UpdateRow<T> = { key: string; head: T; rest: T[]; date: number };
export type UpdateSection<T> = { key: number; label: string; rows: UpdateRow<T>[] };

/** First day of the week as `Intl.Locale.weekInfo` numbers it: 1 Monday … 7 Sunday. */
export type FirstDay = 1 | 2 | 3 | 4 | 5 | 6 | 7;

/** The locale's first weekday (iOS Calendar, Android firstDayOfWeek), Monday when the runtime can't tell. */
export function localeFirstDay(): FirstDay {
  try {
    const loc = new Intl.Locale(
      typeof navigator === 'undefined' ? 'en-GB' : navigator.language,
    ) as unknown as {
      getWeekInfo?: () => { firstDay?: number };
      weekInfo?: { firstDay?: number };
    };
    const d = loc.getWeekInfo?.().firstDay ?? loc.weekInfo?.firstDay;
    if (typeof d === 'number' && Number.isInteger(d) && d >= 1 && d <= 7) return d as FirstDay;
  } catch {
    // fall through
  }
  return 1;
}

/** 00:00 of the local week's first day (`firstDay`, default Monday) containing `t`. */
export function startOfWeek(t: number, firstDay: FirstDay = 1): number {
  const d = new Date(startOfDay(t));
  d.setDate(d.getDate() - ((d.getDay() - (firstDay % 7) + 7) % 7));
  return d.getTime();
}

const newestChapter = <T extends GroupableUpdate>(a: T, b: T) =>
  b.dateUpload - a.dateUpload || b.dateFetch - a.dateFetch || b.chapterId - a.chapterId;

/**
 * Groups updates the way History groups chapters (iOS `RecentsLogic`): per manga over all time (`BySeries`), per
 * manga and week (`ByWeek`), per manga and fetch day (`ByDay`, the default) or one row per chapter (`Never`). The
 * newest chapter is the row, the rest fold under it. Rows sit under day headers (newest day first), by the day of
 * the group's latest fetch.
 */
export function groupUpdates<T extends GroupableUpdate>(
  items: T[],
  mode: UpdatesGrouping,
  now = Date.now(),
  firstDay: FirstDay = localeFirstDay(),
): UpdateSection<T>[] {
  const buckets = new Map<string, T[]>();
  for (const u of items) {
    const key =
      mode === 'BySeries'
        ? `m${u.mangaId}`
        : mode === 'ByWeek'
          ? `m${u.mangaId}/${startOfWeek(u.dateFetch, firstDay)}`
          : mode === 'ByDay'
            ? `m${u.mangaId}/${startOfDay(u.dateFetch)}`
            : `c${u.chapterId}`;
    const list = buckets.get(key);
    if (list) list.push(u);
    else buckets.set(key, [u]);
  }
  const rows: UpdateRow<T>[] = [...buckets].map(([key, list]) => {
    const sorted = [...list].sort(newestChapter);
    return { key, head: sorted[0]!, rest: sorted.slice(1), date: Math.max(...list.map((u) => u.dateFetch)) };
  });
  rows.sort((a, b) => b.date - a.date || b.head.chapterId - a.head.chapterId);
  const sections: UpdateSection<T>[] = [];
  for (const row of rows) {
    const key = startOfDay(row.date);
    let s = sections[sections.length - 1];
    if (!s || s.key !== key) {
      s = { key, label: dayLabel(key, now), rows: [] };
      sections.push(s);
    }
    s.rows.push(row);
  }
  return sections;
}

/** Every chapter of a section, for "Mark all read". */
export const sectionChapters = <T>(s: UpdateSection<T>): T[] => s.rows.flatMap((r) => [r.head, ...r.rest]);
