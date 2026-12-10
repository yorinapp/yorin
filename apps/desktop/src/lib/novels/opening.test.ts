import { describe, expect, it } from 'vitest';
import { chapterOpening } from './opening';

describe('chapterOpening', () => {
  it('splits "Chapter 5: The Stair" into a kicker and a title', () => {
    expect(chapterOpening('Chapter 5: The Stair', 5, 'web')).toEqual({
      kicker: 'Chapter 5',
      title: 'The Stair',
    });
    expect(chapterOpening('5. A Letter', 5, 'light')).toEqual({ kicker: 'Chapter 5', title: 'A Letter' });
    expect(chapterOpening('Ch. 12 - Low Tide', 12, 'web')).toEqual({
      kicker: 'Chapter 12',
      title: 'Low Tide',
    });
  });
  it('keeps a title that has nothing left after the number', () => {
    expect(chapterOpening('Chapter 5', 5, 'web')).toEqual({ kicker: 'Chapter 5', title: 'Chapter 5' });
  });
  it('does not strip another number', () => {
    expect(chapterOpening('Chapter 50: Dusk', 5, 'web').title).toBe('Chapter 50: Dusk');
  });
  it('gives books and unnumbered chapters no kicker', () => {
    expect(chapterOpening('Dusk', 3, 'book')).toEqual({ kicker: '', title: 'Dusk' });
    expect(chapterOpening('Dusk', null, 'web')).toEqual({ kicker: '', title: 'Dusk' });
  });
});
