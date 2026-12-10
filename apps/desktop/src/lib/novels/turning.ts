/**
 * Page turning and status bar, as the settings sheet shows them: the animation names, the tap-zone presets seen as
 * the nine cells they act as, and the sample text of each status item. Pure, so it is tested.
 */
import { TAP_ACTIONS, type StatusItem, type TapAction } from './readerModel';
import type { NovelPrefs } from './prefs';

export const turnKinds: { id: NovelPrefs['pageTurn']; label: string }[] = [
  { id: 'none', label: 'None' },
  { id: 'slide', label: 'Slide' },
  { id: 'cover', label: 'Cover' },
  { id: 'fade', label: 'Fade' },
  { id: 'curl', label: 'Curl' },
  { id: 'scroll', label: 'Scroll' },
];

export const tapPresets: { id: NovelPrefs['tapZones']; label: string }[] = [
  { id: 'edges', label: 'Left / right' },
  { id: 'sides', label: 'Wide sides' },
  { id: 'bottom', label: 'Bottom half' },
  { id: 'grid', label: '3 × 3 grid' },
  { id: 'off', label: 'Off' },
];

export const tapLabels: Record<TapAction, string> = {
  prev: 'Back',
  next: 'Next',
  menu: 'Menu',
  bookmark: 'Bookmark',
  none: 'Nothing',
};

/** The nine cells (row by row) a preset acts as; `grid` is the custom mapping. Wide sides is drawn as left and right
 * columns (its centre strip is narrower than a third). */
export function presetCells(zones: NovelPrefs['tapZones'], grid: string): TapAction[] {
  const col: TapAction[] = ['prev', 'menu', 'next'];
  switch (zones) {
    case 'edges':
    case 'sides':
      return [...col, ...col, ...col];
    case 'bottom':
      return ['prev', 'menu', 'prev', 'next', 'next', 'next', 'next', 'next', 'next'];
    case 'off':
      return Array<TapAction>(9).fill('menu');
    default: {
      const cells = grid.split(',') as TapAction[];
      return cells.length === 9 ? cells : [...col, ...col, ...col];
    }
  }
}

/** The grid after a click on `cell`: its action becomes the next one in the list. */
export function cycleCell(cells: TapAction[], cell: number): string {
  const out = [...cells];
  const at = TAP_ACTIONS.indexOf(out[cell] ?? 'none');
  out[cell] = TAP_ACTIONS[(at + 1) % TAP_ACTIONS.length]!;
  return out.join(',');
}

/** The items a slot can show on the desktop (it has no battery reading). */
export const statusChoices: { id: StatusItem; label: string; sample: string }[] = [
  { id: 'none', label: 'Nothing', sample: '' },
  { id: 'chapterTitle', label: 'Chapter title', sample: 'The Stair' },
  { id: 'bookTitle', label: 'Book title', sample: 'Two Harbours' },
  { id: 'pageChapter', label: 'Page in chapter', sample: '4 / 12' },
  { id: 'pageBook', label: 'Page in book', sample: '142 / 356' },
  { id: 'percentBook', label: 'Percent of book', sample: '40%' },
  { id: 'percentChapter', label: 'Percent of chapter', sample: '33%' },
  { id: 'timeLeftChapter', label: 'Time left in chapter', sample: '7 min left' },
  { id: 'timeLeftBook', label: 'Time left in book', sample: '5 h 2 min left' },
  { id: 'clock', label: 'Clock', sample: '9:41 AM' },
];

export const sampleOf = (item: StatusItem): string => statusChoices.find((c) => c.id === item)?.sample ?? '';
