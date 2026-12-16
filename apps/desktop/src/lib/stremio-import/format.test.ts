import { describe, expect, it } from 'vitest';
import { accountLine, lastImportLine, number } from './format';

describe('stremio import format', () => {
  const now = new Date(2026, 11, 15, 18, 0);
  it('says today for the same day', () => {
    expect(lastImportLine(new Date(2026, 11, 15, 14, 20).getTime(), now)).toMatch(/^last import today, /);
  });
  it('names another day', () => {
    expect(lastImportLine(new Date(2026, 11, 3, 14, 20).getTime(), now)).toMatch(/^last import .*3.*, /);
  });
  it('has nothing before the first import', () => {
    expect(lastImportLine(null, now)).toBeNull();
    expect(accountLine('you@example.com', null, now)).toBe('you@example.com');
    expect(accountLine('', null, now)).toBe('Signed in');
  });
  it('groups thousands', () => {
    expect(number(1204)).toBe('1,204');
  });
});
