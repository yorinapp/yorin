import { describe, expect, it } from 'vitest';
import { OPDS_AUTH_PREFIX } from './api';
import {
  authorLine,
  formatLine,
  isAuthError,
  isOffline,
  maskedUrl,
  OPDS_PRESETS,
  presetOf,
  presetUrl,
  serverLine,
  validateAddress,
} from './opds';

describe('OPDS presets', () => {
  it('make the catalog address each server serves', () => {
    expect(presetUrl('calibre', 'https://books.home.example/')).toBe('https://books.home.example/opds');
    expect(presetUrl('komga', 'http://192.168.1.20:25600')).toBe(
      'http://192.168.1.20:25600/opds/v1.2/catalog',
    );
    expect(presetUrl('kavita', 'https://kavita.home.example/', ' abc-123 ')).toBe(
      'https://kavita.home.example/api/opds/abc-123',
    );
    expect(presetUrl('standard', '')).toBe('https://standardebooks.org/feeds/opds');
    expect(presetUrl('custom', ' https://example.org/opds/ ')).toBe('https://example.org/opds');
  });
  it('say what is missing', () => {
    expect(presetUrl('kavita', 'https://kavita.home.example', '')).toBeNull();
    expect(presetUrl('calibre', '  ')).toBeNull();
    expect(validateAddress(null)).toMatch(/Enter/);
    expect(validateAddress('books.example')).toMatch(/look like/);
    expect(validateAddress('ftp://books.example/opds')).toMatch(/https/);
    expect(validateAddress('https://books.example/opds')).toBeNull();
  });
  it('keep one preset per server the plan names', () => {
    expect(OPDS_PRESETS.map((p) => p.id)).toEqual(['custom', 'calibre', 'kavita', 'komga', 'standard']);
    expect(presetOf('standard').userLabel).toMatch(/Patrons Circle/);
    expect(presetOf('kavita').needsKey).toBe(true);
  });
  it('hide the API key in an address that is shown', () => {
    expect(maskedUrl('https://kavita.example/api/opds/0000-demo')).toBe(
      'https://kavita.example/api/opds/••••',
    );
    expect(maskedUrl('https://kavita.example/api/opds/0000-demo/series/3')).toBe(
      'https://kavita.example/api/opds/••••/series/3',
    );
    expect(maskedUrl('https://books.example/opds')).toBe('https://books.example/opds');
  });
});

describe('OPDS errors and lines', () => {
  it('tell a sign-in problem from a network one', () => {
    const auth = { kind: 'Source', message: `${OPDS_AUTH_PREFIX}: books.example asked for a password.` };
    expect(isAuthError(auth)).toBe(true);
    expect(isAuthError({ kind: 'Source', message: 'books.example answered with HTTP 500.' })).toBe(false);
    expect(isAuthError(new Error('x'))).toBe(false);
    expect(isOffline({ kind: 'Network', message: 'no route' })).toBe(true);
    expect(isOffline({ kind: 'Timeout', message: 'slow' })).toBe(true);
    expect(isOffline(auth)).toBe(false);
  });
  it('write the server line', () => {
    expect(serverLine({ host: 'books.example', user: 'reader', hasPassword: true })).toBe(
      'books.example · reader',
    );
    expect(serverLine({ host: 'books.example', user: '', hasPassword: false })).toBe('books.example');
    expect(serverLine({ host: 'h', user: 'a@b.c', hasPassword: false })).toBe(
      'h · a@b.c · no password saved',
    );
  });
  it('write authors and formats', () => {
    expect(authorLine([])).toBe('');
    expect(authorLine(['A'])).toBe('A');
    expect(authorLine(['A', 'B'])).toBe('A and B');
    expect(authorLine(['A', 'B', 'C', 'D'])).toBe('A, B and 2 more');
    expect(formatLine(['EPUB', 'PDF'])).toBe('EPUB · PDF');
  });
});
