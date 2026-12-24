import { describe, expect, it } from 'vitest';
import { clock, failureText, size } from './format';

describe('translation format', () => {
  it('sizes', () => {
    expect(size(212 * 1024 * 1024)).toBe('212 MB');
    expect(size(850 * 1024)).toBe('850 KB');
    expect(size(0)).toBe('0 KB');
    expect(size(3.4 * 1024 ** 3)).toBe('3.4 GB');
  });
  it('clock', () => {
    expect(clock(0)).toBe('0:00');
    expect(clock(760)).toBe('12:40');
    expect(clock(3725)).toBe('1:02:05');
  });
  it('failures offer the other modes', () => {
    expect(failureText('rateLimited', '')).toContain('On device');
    expect(failureText('noKey', 'Add your DeepL key first')).toBe('Add your DeepL key first');
  });
});
