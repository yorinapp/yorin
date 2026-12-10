import { describe, expect, it } from 'vitest';
import { coverTitle, isNovelKind, titleHue } from './poster';

describe('generated novel covers', () => {
  it('derives a stable hue from the title, ignoring case and outer spaces', () => {
    expect(titleHue('The Quiet River')).toBe(titleHue('  the quiet river '));
    expect(titleHue('The Quiet River')).not.toBe(titleHue('Silver Moon'));
    const h = titleHue('Anything');
    expect(h).toBeGreaterThanOrEqual(0);
    expect(h).toBeLessThan(360);
    expect(titleHue(null)).toBe(titleHue(''));
  });
  it('shortens very long titles', () => {
    expect(coverTitle('  A   B ')).toBe('A B');
    expect(coverTitle('x'.repeat(200)).length).toBe(70);
  });
  it('is for the novel kinds only', () => {
    expect(isNovelKind('novels')).toBe(true);
    expect(isNovelKind('novel')).toBe(true);
    expect(isNovelKind('manga')).toBe(false);
  });
});
