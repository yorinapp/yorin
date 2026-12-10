import { describe, expect, it } from 'vitest';
import type { ContinueCard } from '$lib/ipc/bindings';
import { accent, clock, detail, eyebrow, fraction, positionAt, showsContinueOn, since } from './format';

const card = (over: Partial<ContinueCard> = {}): ContinueCard => ({
  deviceId: 'd1',
  deviceName: 'iPhone',
  at: 1_000_000,
  kind: 'media',
  playing: true,
  title: 'Frieren',
  cover: null,
  unitLabel: 'S1 E4',
  position: 1_421_000,
  length: 1_450_000,
  sourceName: 'Cinemeta',
  providerName: null,
  now: 1_000_000,
  ...over,
});

describe('continue on card text', () => {
  it('formats clocks', () => {
    expect(clock(23 * 60_000 + 41_000)).toBe('23:41');
    expect(clock(3_725_000)).toBe('1:02:05');
    expect(clock(-1)).toBe('0:00');
  });

  it('says how long ago', () => {
    expect(since(10_000)).toBe('just now');
    expect(since(5 * 60_000)).toBe('5 min ago');
    expect(since(2 * 3_600_000)).toBe('2 h ago');
    expect(since(30 * 3_600_000)).toBe('yesterday');
    expect(since(3 * 86_400_000)).toBe('3 days ago');
  });

  it('runs a playing video on and caps it at the length', () => {
    const c = card();
    expect(positionAt(c, 5000)).toBe(1_426_000);
    expect(positionAt(c, 60_000)).toBe(1_450_000);
    expect(positionAt(card({ playing: false }), 5000)).toBe(1_421_000);
    expect(positionAt(card({ kind: 'manga', position: 13, length: 31 }), 5000)).toBe(13);
  });

  it('writes the playing card like the board', () => {
    const c = card();
    expect(eyebrow(c, 0)).toBe('Watching now on iPhone');
    expect(detail(c, 0)).toBe('S1 E4 · 23:41 of 24:10');
    expect(fraction(c, 0)).toBeCloseTo(0.98, 1);
  });

  it('writes paused video and reading cards', () => {
    const movie = card({
      playing: false,
      unitLabel: 'Movie',
      position: 4_325_000,
      length: 10_000_000,
      deviceName: 'Living room TV',
      at: 0,
      now: 30 * 3_600_000,
    });
    expect(eyebrow(movie, 0)).toBe('Living room TV · yesterday');
    expect(detail(movie, 0)).toBe('Continue from 1:12:05');
    const manga = card({
      kind: 'manga',
      playing: false,
      unitLabel: 'Ch. 42',
      position: 13,
      length: 31,
      deviceName: 'iPad',
      at: 0,
      now: 2 * 3_600_000,
    });
    expect(eyebrow(manga, 0)).toBe('iPad · 2 h ago');
    expect(detail(manga, 0)).toBe('Ch. 42 · page 14 of 31');
    expect(fraction(manga, 0)).toBeCloseTo(14 / 31);
    expect(eyebrow({ ...manga, playing: true }, 0)).toBe('Reading now on iPad');
    expect(
      detail(card({ kind: 'manga', position: 3, length: 0, unitLabel: 'Ch. 1', playing: false }), 0),
    ).toBe('Ch. 1 · page 4');
  });

  it('picks the bar colour by kind', () => {
    expect(accent(card({ kind: 'manga' }))).toBe('var(--mode-manga)');
    expect(accent(card({ unitLabel: 'Movie' }))).toBe('var(--mode-movies)');
    expect(accent(card())).toBe('var(--mode-anime)');
  });
});

describe('showsContinueOn', () => {
  it('needs an active account and the show setting on', () => {
    expect(showsContinueOn(true, { continueOnShow: true })).toBe(true);
    expect(showsContinueOn(true, null)).toBe(true);
    expect(showsContinueOn(true, { continueOnShow: false })).toBe(false);
    expect(showsContinueOn(false, { continueOnShow: true })).toBe(false);
  });
});
