import { describe, expect, it } from 'vitest';
import {
  panelTabs,
  pausedDetails,
  qualityBadge,
  remainingText,
  seekNotice,
  seekSections,
  sectionAt,
  sectionFill,
  shortcutGroups,
  speedText,
  stepSpeed,
  togglePanel,
  visibleTab,
} from './chrome';

const both = { episodes: true, sources: true };

describe('panel tabs', () => {
  it('lists only what the title offers', () => {
    expect(panelTabs(both).map((t) => t.id)).toEqual(['episodes', 'tracks', 'sources']);
    expect(panelTabs({ episodes: false, sources: true }).map((t) => t.id)).toEqual(['tracks', 'sources']);
  });
  it('opens, switches and closes by tab', () => {
    expect(togglePanel(null, 'episodes', both)).toBe('episodes');
    expect(togglePanel('episodes', 'tracks', both)).toBe('tracks');
    expect(togglePanel('tracks', 'tracks', both)).toBeNull();
  });
  it('ignores a tab the title lacks', () => {
    expect(togglePanel(null, 'episodes', { episodes: false, sources: true })).toBeNull();
    expect(togglePanel('tracks', 'episodes', { episodes: false, sources: true })).toBe('tracks');
  });
  it('falls back to Audio & subs when the tab went away', () => {
    expect(visibleTab('episodes', { episodes: false, sources: true })).toBe('tracks');
    expect(visibleTab('sources', both)).toBe('sources');
  });
});

describe('time and speed', () => {
  it('reads the time remaining', () => {
    expect(remainingText(146, 49)).toBe('−1:37');
    expect(remainingText(146, 200)).toBe('−0:00');
    expect(remainingText(0, 0)).toBe('--:--');
  });
  it('steps through the speed menu and stops at its ends', () => {
    expect(stepSpeed(1, 1)).toBe(1.25);
    expect(stepSpeed(1, -1)).toBe(0.75);
    expect(stepSpeed(2, 1)).toBe(2);
    expect(stepSpeed(0.5, -1)).toBe(0.5);
    expect(stepSpeed(1.2, 1)).toBe(1.5);
    expect(speedText(1.5)).toBe('1.5×');
  });
  it('words the key feedback', () => {
    expect(seekNotice(10)).toBe('+10 s');
    expect(seekNotice(-60)).toBe('−1 min');
  });
});

describe('seek sections', () => {
  const marks = [
    { start: 10, end: 40, label: 'Opening' },
    { start: 130, end: 150, label: 'Ending' },
  ];
  it('splits the bar around the marks', () => {
    expect(seekSections(marks, 150)).toEqual([
      { start: 0, end: 10, label: null },
      { start: 10, end: 40, label: 'Opening' },
      { start: 40, end: 130, label: null },
      { start: 130, end: 150, label: 'Ending' },
    ]);
  });
  it('is one section without marks or a runtime', () => {
    expect(seekSections([], 100)).toEqual([{ start: 0, end: 100, label: null }]);
    expect(seekSections(marks, 0)).toHaveLength(1);
  });
  it('clips marks to the runtime and drops empty ones', () => {
    expect(
      seekSections(
        [
          { start: 90, end: 200, label: 'Ending' },
          { start: 5, end: 5, label: 'x' },
        ],
        100,
      ),
    ).toEqual([
      { start: 0, end: 90, label: null },
      { start: 90, end: 100, label: 'Ending' },
    ]);
  });
  it('finds the section under a time and how full it is', () => {
    const s = seekSections(marks, 150);
    expect(sectionAt(s, 12)?.label).toBe('Opening');
    expect(sectionAt(s, 60)?.label).toBeNull();
    expect(sectionFill(s[1]!, 25)).toBe(0.5);
    expect(sectionFill(s[1]!, 5)).toBe(0);
    expect(sectionFill(s[1]!, 90)).toBe(1);
  });
});

describe('quality badge', () => {
  it('says HD from 720p and 4K from 2160p', () => {
    expect(qualityBadge({ quality: '1080p' })).toBe('HD');
    expect(qualityBadge({ quality: '720p' })).toBe('HD');
    expect(qualityBadge({ quality: '2160p' })).toBe('4K');
    expect(qualityBadge({ quality: 'auto', tags: { resolution: '4K' } })).toBe('4K');
    expect(qualityBadge({ quality: '480p' })).toBeNull();
    expect(qualityBadge({ quality: 'auto' })).toBeNull();
    expect(qualityBadge(null)).toBeNull();
  });
});

describe('shortcut sheet', () => {
  const all = (mac: boolean) => shortcutGroups(mac).flatMap((g) => g.rows);
  it('shows the command key by platform', () => {
    expect(all(true).find((r) => r.label === 'Translate subtitles')?.keys).toEqual(['⌘', 'T']);
    expect(all(false).find((r) => r.label === 'Pop out')?.keys).toEqual(['⇧', 'Ctrl', 'P']);
  });
  it('lists the new shortcuts', () => {
    expect(
      all(true)
        .filter((r) => r.isNew)
        .map((r) => r.label),
    ).toEqual(['Back or forward 1 min', 'Slower or faster', 'This list']);
  });
});

describe('paused screen', () => {
  const episode = { name: 'Gran Dillama', season: 1, number: 2, summary: 'Koro wants the grass.' };
  it('names the episode, the show, the place and the runtime', () => {
    expect(pausedDetails({ show: 'Caminandes', movie: false, episode, duration: 146 })).toEqual({
      title: 'Gran Dillama',
      line: 'Caminandes · Season 1 · Episode 2 · 2:26',
      description: 'Koro wants the grass.',
    });
  });
  it('shows a movie by its title and runtime, and skips what is unknown', () => {
    expect(pausedDetails({ show: 'Sintel', movie: true, episode: null, duration: 888 })).toEqual({
      title: 'Sintel',
      line: '14:48',
      description: null,
    });
    expect(
      pausedDetails({
        show: 'Show',
        movie: false,
        episode: { ...episode, season: -1, number: -1, summary: ' ' },
        duration: 0,
      }),
    ).toEqual({ title: 'Gran Dillama', line: 'Show', description: null });
  });
});
