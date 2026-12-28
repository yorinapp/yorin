import { formatTime } from './model.svelte';

/**
 * Pure logic of the player chrome (docs/design/player-desktop): the one right panel's tabs and what opens them, the
 * seek bar's sections and remaining time, speed stepping, the key feedback text, the quality badge and the shortcut
 * sheet. Kept apart from the components so it is unit-tested.
 */

export type PanelTab = 'episodes' | 'tracks' | 'sources';

export const PANEL_TABS: { id: PanelTab; label: string }[] = [
  { id: 'episodes', label: 'Episodes' },
  { id: 'tracks', label: 'Audio & subs' },
  { id: 'sources', label: 'Sources' },
];

export type PanelAvailable = { episodes: boolean; sources: boolean };

/** The tabs a title offers: a movie has no Episodes. */
export function panelTabs(available: PanelAvailable) {
  return PANEL_TABS.filter((t) => t.id === 'tracks' || available[t.id]);
}

/** What a shortcut or button does to the panel: opens its tab, switches to it, or closes it when it already shows. */
export function togglePanel(
  current: PanelTab | null,
  tab: PanelTab,
  available: PanelAvailable,
): PanelTab | null {
  if (tab !== 'tracks' && !available[tab]) return current;
  return current === tab ? null : tab;
}

/** The tab to show: the asked one, else the first available (an Episodes tab that went away falls back). */
export function visibleTab(tab: PanelTab, available: PanelAvailable): PanelTab {
  return panelTabs(available).some((t) => t.id === tab) ? tab : 'tracks';
}

/** The right-hand time: "−1:37", or "--:--" without a duration. */
export function remainingText(duration: number, position: number): string {
  if (!(duration > 0)) return '--:--';
  return '−' + formatTime(Math.max(0, duration - position));
}

export const SPEEDS = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];

/** The next speed through the menu's steps (`<` slower, `>` faster), stopping at the ends. */
export function stepSpeed(current: number, direction: 1 | -1): number {
  const i = SPEEDS.reduce(
    (best, s, n) => (Math.abs(s - current) < Math.abs(SPEEDS[best]! - current) ? n : best),
    0,
  );
  return SPEEDS[Math.max(0, Math.min(SPEEDS.length - 1, i + direction))]!;
}

export const speedText = (s: number) => `${s}×`;

/** "+10 s", "−1 min": the feedback for a key seek. */
export function seekNotice(seconds: number): string {
  const sign = seconds < 0 ? '−' : '+';
  const a = Math.abs(seconds);
  return a >= 60 && a % 60 === 0 ? `${sign}${a / 60} min` : `${sign}${a} s`;
}

export type Section = { start: number; end: number; label: string | null };

/**
 * The seek bar's sections: the marked ones (opening, ending…) and the stretches between, in order, each drawn with a
 * small gap. Marks are clipped to the runtime and overlaps are cut so sections never cross.
 */
export function seekSections(
  marks: { start: number; end: number; label: string }[],
  duration: number,
): Section[] {
  if (!(duration > 0)) return [{ start: 0, end: 1, label: null }];
  const out: Section[] = [];
  let at = 0;
  for (const m of [...marks].sort((a, b) => a.start - b.start)) {
    const start = Math.max(at, Math.min(m.start, duration));
    const end = Math.min(m.end, duration);
    if (!(end > start)) continue;
    if (start > at) out.push({ start: at, end: start, label: null });
    out.push({ start, end, label: m.label });
    at = end;
  }
  if (at < duration) out.push({ start: at, end: duration, label: null });
  return out;
}

/** The section under a time, for the hover card's label. */
export function sectionAt(sections: Section[], t: number): Section | null {
  return sections.find((s) => t >= s.start && t < s.end) ?? sections.at(-1) ?? null;
}

/** 0-1: how much of a section a position covers. */
export function sectionFill(s: Pick<Section, 'start' | 'end'>, position: number): number {
  if (!(s.end > s.start)) return 0;
  return Math.max(0, Math.min(1, (position - s.start) / (s.end - s.start)));
}

/** "HD" from 720p, "4K" from 2160p; nothing below. Reads the stream's resolution tag, else its quality text. */
export function qualityBadge(
  stream: { quality: string; tags?: { resolution?: string | null } } | null,
): 'HD' | '4K' | null {
  if (!stream) return null;
  const text = stream.tags?.resolution ?? stream.quality;
  if (/4k|uhd/i.test(text)) return '4K';
  const h = Number(/(\d{3,4})\s*p/i.exec(text)?.[1] ?? 0);
  if (h >= 2160) return '4K';
  return h >= 720 ? 'HD' : null;
}

export type ShortcutRow = { label: string; keys: string[]; isNew?: boolean };
export type ShortcutGroup = { title: string; rows: ShortcutRow[] };

/** The shortcut sheet: ⌘ on macOS, Ctrl elsewhere. */
export function shortcutGroups(mac: boolean): ShortcutGroup[] {
  const mod = mac ? '⌘' : 'Ctrl';
  return [
    {
      title: 'Playback',
      rows: [
        { label: 'Play or pause', keys: ['Space'] },
        { label: 'Back or forward 10 s', keys: ['←', '→'] },
        { label: 'Back or forward 1 min', keys: ['⇧', '←', '→'], isNew: true },
        { label: 'Volume', keys: ['↑', '↓'] },
        { label: 'Slower or faster', keys: ['<', '>'], isNew: true },
        { label: 'Skip opening or ending', keys: ['S'] },
        { label: 'Next episode', keys: ['N'] },
      ],
    },
    {
      title: 'Panels and window',
      rows: [
        { label: 'Episodes', keys: ['E'] },
        { label: 'Audio and subtitles', keys: ['C'] },
        { label: 'Translate subtitles', keys: [mod, 'T'] },
        { label: 'Full screen', keys: ['F'] },
        { label: 'Mini player', keys: ['M'] },
        { label: 'Pop out', keys: ['⇧', mod, 'P'] },
        { label: 'This list', keys: ['?'], isNew: true },
      ],
    },
  ];
}

/** The system asks for less motion: transitions and fades run for 0 ms. */
export const reducedMotion = () =>
  typeof matchMedia !== 'undefined' && matchMedia('(prefers-reduced-motion: reduce)').matches;

/**
 * The paused screen's text. A show: the episode's name, then "Show · Season 1 · Episode 2 · 2:26"; a movie: its title
 * over its runtime. The description is the episode's summary, if there is one.
 */
export function pausedDetails(i: {
  show: string;
  movie: boolean;
  episode: { name: string; season: number; number: number; summary: string | null } | null;
  duration: number;
}): { title: string; line: string; description: string | null } {
  const runtime = i.duration > 0 ? formatTime(i.duration) : null;
  if (i.movie || !i.episode)
    return { title: i.show, line: runtime ?? '', description: i.episode?.summary || null };
  const e = i.episode;
  const line = [
    i.show,
    e.season > 0 ? `Season ${e.season}` : null,
    e.number >= 0 ? `Episode ${Number.isInteger(e.number) ? e.number : e.number.toFixed(1)}` : null,
    runtime,
  ]
    .filter(Boolean)
    .join(' · ');
  return { title: e.name || i.show, line, description: e.summary?.trim() || null };
}
