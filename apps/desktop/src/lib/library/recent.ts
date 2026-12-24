// "Recently added": the titles added to the library in the last 30 days, newest first, at most 20 (the Home row and
// its "See all", same rules as iOS and Android).

const DAY = 86_400_000;
export const RECENT_DAYS = 30;
export const RECENT_MAX = 20;

/** Titles added within `days` before `now`, newest first (equal times keep their order), at most `max`. */
export function recentlyAdded<T>(
  items: readonly T[],
  addedAt: (item: T) => number | null | undefined,
  now: number,
  days = RECENT_DAYS,
  max = RECENT_MAX,
): T[] {
  return items
    .map((item, index) => ({ item, index, at: addedAt(item) ?? 0 }))
    .filter((x) => x.at > 0 && x.at <= now + DAY && now - x.at <= days * DAY)
    .sort((a, b) => b.at - a.at || a.index - b.index)
    .slice(0, max)
    .map((x) => x.item);
}

/** The caption under a cover: "Added today", "Added 2 days ago", "Added 1 week ago". */
export function addedLabel(at: number, now: number): string {
  const days = Math.max(0, Math.floor((now - at) / DAY));
  if (days === 0) return 'Added today';
  if (days === 1) return 'Added yesterday';
  if (days < 7) return `Added ${days} days ago`;
  const weeks = Math.floor(days / 7);
  return `Added ${weeks} ${weeks === 1 ? 'week' : 'weeks'} ago`;
}
