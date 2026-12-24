import { describe, expect, it } from 'vitest';
import { addedLabel, recentlyAdded } from './recent';

const DAY = 86_400_000;
const now = 1_800_000_000_000;
const t = (id: string, daysAgo: number | null) => ({ id, at: daysAgo === null ? 0 : now - daysAgo * DAY });

describe('recentlyAdded', () => {
  it('keeps the last 30 days, newest first', () => {
    const items = [t('old', 31), t('a', 10), t('b', 1), t('none', null), t('edge', 30)];
    expect(recentlyAdded(items, (i) => i.at, now).map((i) => i.id)).toEqual(['b', 'a', 'edge']);
  });

  it('caps at 20 and is empty when nothing is recent', () => {
    const many = Array.from({ length: 25 }, (_, i) => t(`t${i}`, i + 1));
    const out = recentlyAdded(many, (i) => i.at, now);
    expect(out).toHaveLength(20);
    expect(out[0]!.id).toBe('t0');
    expect(recentlyAdded([t('x', 90)], (i) => i.at, now)).toEqual([]);
  });

  it('keeps the order of equal times', () => {
    const items = [t('a', 2), t('b', 2)];
    expect(recentlyAdded(items, (i) => i.at, now).map((i) => i.id)).toEqual(['a', 'b']);
  });
});

describe('addedLabel', () => {
  it('reads like the board', () => {
    expect(addedLabel(now, now)).toBe('Added today');
    expect(addedLabel(now - DAY, now)).toBe('Added yesterday');
    expect(addedLabel(now - 2 * DAY, now)).toBe('Added 2 days ago');
    expect(addedLabel(now - 7 * DAY, now)).toBe('Added 1 week ago');
    expect(addedLabel(now - 15 * DAY, now)).toBe('Added 2 weeks ago');
  });
});
