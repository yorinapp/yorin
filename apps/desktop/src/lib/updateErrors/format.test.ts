import { describe, expect, it } from 'vitest';
import { updateErrorLabel } from './menu';
import { canMigrate, failedText, headerText, reasonText, relativeTime } from './format';

const MIN = 60_000;
const now = 1_800_000_000_000;

describe('update errors text', () => {
  it('counts titles', () => {
    expect(failedText(1)).toBe("1 title couldn't update");
    expect(failedText(6)).toBe("6 titles couldn't update");
  });

  it('says how long ago', () => {
    expect(relativeTime(now - 20_000, now)).toBe('just now');
    expect(relativeTime(now - 10 * MIN, now)).toBe('10 min ago');
    expect(relativeTime(now - 60 * MIN, now)).toBe('1 hour ago');
    expect(relativeTime(now - 3 * 24 * 60 * MIN, now)).toBe('3 days ago');
    expect(relativeTime(now - 15 * 24 * 60 * MIN, now)).toBe('2 weeks ago');
  });

  it('writes the header like the board', () => {
    expect(headerText(6, now - 10 * MIN, now)).toBe("6 titles couldn't update · Last update 10 min ago");
    expect(headerText(0, now - 10 * MIN, now)).toBe('Last update 10 min ago');
    expect(headerText(2, null, now)).toBe("2 titles couldn't update");
  });

  it('shows the message for other errors', () => {
    expect(reasonText({ reason: 'network', message: 'dns' })).toBe('Network error');
    expect(reasonText({ reason: 'other', message: 'Bad chapter list' })).toBe('Bad chapter list');
    expect(reasonText({ reason: 'other', message: ' ' })).toBe('Something went wrong');
  });

  it('offers Migrate for manga that its source lost', () => {
    expect(canMigrate({ library: 'manga', reason: 'notFound' })).toBe(true);
    expect(canMigrate({ library: 'manga', reason: 'sourceMissing' })).toBe(true);
    expect(canMigrate({ library: 'media', reason: 'notFound' })).toBe(false);
    expect(canMigrate({ library: 'manga', reason: 'network' })).toBe(false);
  });
});

describe('library menu entry', () => {
  it('shows the count when there are errors', () => {
    expect(updateErrorLabel(3)).toBe('Update errors (3)');
    expect(updateErrorLabel(0)).toBe('Update errors');
  });
});
