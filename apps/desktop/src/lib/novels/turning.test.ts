import { describe, expect, it } from 'vitest';
import { DEFAULT_TAP_GRID } from './readerModel';
import { cycleCell, presetCells, sampleOf } from './turning';

describe('tap zone cells', () => {
  it('draws each preset as nine cells', () => {
    expect(presetCells('edges', DEFAULT_TAP_GRID)).toEqual([
      'prev',
      'menu',
      'next',
      'prev',
      'menu',
      'next',
      'prev',
      'menu',
      'next',
    ]);
    expect(
      presetCells('bottom', '')
        .slice(3)
        .every((c) => c === 'next'),
    ).toBe(true);
    expect(presetCells('off', '').every((c) => c === 'menu')).toBe(true);
    expect(presetCells('grid', 'next,none,prev,bookmark,menu,bookmark,next,none,prev')[3]).toBe('bookmark');
  });
  it('cycles a cell through prev, next, menu, bookmark, nothing', () => {
    let cells = presetCells('edges', '');
    const seen: string[] = [];
    for (let i = 0; i < 5; i++) {
      cells = cycleCell(cells, 0).split(',') as typeof cells;
      seen.push(cells[0]!);
    }
    expect(seen).toEqual(['next', 'menu', 'bookmark', 'none', 'prev']);
  });
  it('has sample text for the status items', () => {
    expect(sampleOf('pageBook')).toBe('142 / 356');
    expect(sampleOf('none')).toBe('');
  });
});
