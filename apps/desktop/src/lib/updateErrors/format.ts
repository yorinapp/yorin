import type { UpdateError, UpdateReason } from './types';

export const reasonLabels: Record<UpdateReason, string> = {
  noResponse: "Source didn't respond",
  network: 'Network error',
  notFound: 'Title not found on source',
  sourceMissing: 'Source not installed',
  other: 'Something went wrong',
};

export const reasonIcons: Record<UpdateReason, string> = {
  noResponse: 'timer',
  network: 'wifi-off',
  notFound: 'search-x',
  sourceMissing: 'unplug',
  other: 'alert',
};

/** The reason as shown: "Other" carries the error's own message. */
export function reasonText(e: Pick<UpdateError, 'reason' | 'message'>): string {
  if (e.reason !== 'other') return reasonLabels[e.reason];
  const m = e.message.trim();
  return m ? m : reasonLabels.other;
}

/** A title that moved or was removed on its source can be migrated instead of retried (manga has the flow). */
export const canMigrate = (e: Pick<UpdateError, 'library' | 'reason'>): boolean =>
  e.library === 'manga' && (e.reason === 'notFound' || e.reason === 'sourceMissing');

export function titlesCount(n: number): string {
  return `${n.toLocaleString('en-GB')} ${n === 1 ? 'title' : 'titles'}`;
}

/** "6 titles couldn't update" ("1 title couldn't update"). */
export const failedText = (n: number): string => `${titlesCount(n)} couldn't update`;

/** "just now", "10 min ago", "3 hours ago", "2 days ago", "4 weeks ago". */
export function relativeTime(t: number, now = Date.now()): string {
  const s = Math.max(0, now - t) / 1000;
  if (s < 60) return 'just now';
  const plural = (n: number, unit: string) => `${n} ${unit}${n === 1 ? '' : 's'} ago`;
  if (s < 3600) return `${Math.floor(s / 60)} min ago`;
  if (s < 86400) return plural(Math.floor(s / 3600), 'hour');
  if (s < 86400 * 7) return plural(Math.floor(s / 86400), 'day');
  return plural(Math.floor(s / 86400 / 7), 'week');
}

/** The sheet's subtitle: "6 titles couldn't update · Last update 10 min ago". */
export function headerText(count: number, finishedAt: number | null, now = Date.now()): string {
  const last = finishedAt ? `Last update ${relativeTime(finishedAt, now)}` : '';
  if (count === 0) return last || 'No update yet';
  return [failedText(count), last].filter(Boolean).join(' · ');
}
