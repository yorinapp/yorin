import { describe, expect, it } from 'vitest';
import { encodeQr, qrPath } from './qr.ts';

describe('qr', () => {
  it('fits the download URL in version 2 and draws the three finder patterns', () => {
    const q = encodeQr('https://yorin.app/download');
    expect(q.version).toBe(2);
    expect(q.size).toBe(25);
    for (const [cx, cy] of [
      [3, 3],
      [q.size - 4, 3],
      [3, q.size - 4],
    ] as const) {
      expect(q.modules[cy]![cx]).toBe(true);
      expect(q.modules[cy]![cx - 2]).toBe(false);
      expect(q.modules[cy]![cx - 3]).toBe(true);
    }
  });

  it('refuses text that does not fit', () => {
    expect(() => encodeQr('x'.repeat(200))).toThrow();
  });

  it('writes a path with a quiet zone', () => {
    const { d, viewBox } = qrPath(encodeQr('hi'), 2);
    expect(viewBox).toBe('0 0 25 25');
    expect(d.startsWith('M')).toBe(true);
  });
});
