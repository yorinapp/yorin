import { isApiError } from '$lib/api/errors';
import { OPDS_AUTH_PREFIX } from './api';

/**
 * OPDS servers (`docs/NOVELS_PLAN.md`, Phase 3): the presets of the add-server sheet and the small rules around
 * errors and paging. The address saved is the catalog's start page; the source id is `md5("opds/" + url + "/" +
 * user)`, made by the core.
 */

const STANDARD_EBOOKS_URL = () => 'https://standardebooks.org/feeds/opds';

export type OpdsPresetId = 'custom' | 'calibre' | 'kavita' | 'komga' | 'standard';

export interface OpdsPreset {
  id: OpdsPresetId;
  label: string;
  /** What the first field asks for. */
  addressLabel: string;
  addressHint: string;
  /** Kavita puts its API key in the address. */
  needsKey: boolean;
  /** The user field's label and the password's, when they are not the usual ones. */
  userLabel: string;
  passwordLabel: string;
  note: string;
}

export const OPDS_PRESETS: OpdsPreset[] = [
  {
    id: 'custom',
    label: 'Other',
    addressLabel: 'Catalog address',
    addressHint: 'https://example.org/opds',
    needsKey: false,
    userLabel: 'Username',
    passwordLabel: 'Password',
    note: 'Any OPDS 1.2 (Atom) or 2.0 (JSON) catalog. Leave the username empty when it needs none.',
  },
  {
    id: 'calibre',
    label: 'Calibre-Web',
    addressLabel: 'Server address',
    addressHint: 'https://books.home.example',
    needsKey: false,
    userLabel: 'Username',
    passwordLabel: 'Password',
    note: 'The catalog is the server’s /opds page.',
  },
  {
    id: 'kavita',
    label: 'Kavita',
    addressLabel: 'Server address',
    addressHint: 'https://kavita.home.example',
    needsKey: true,
    userLabel: 'Username',
    passwordLabel: 'Password',
    note: 'The API key is in Kavita under User settings › OPDS. It signs you in, so no password is needed.',
  },
  {
    id: 'komga',
    label: 'Komga',
    addressLabel: 'Server address',
    addressHint: 'http://192.168.1.20:25600',
    needsKey: false,
    userLabel: 'Username',
    passwordLabel: 'Password',
    note: 'The catalog is /opds/v1.2/catalog.',
  },
  {
    id: 'standard',
    label: 'Standard Ebooks',
    addressLabel: 'Catalog address',
    addressHint: STANDARD_EBOOKS_URL(),
    needsKey: false,
    userLabel: 'Patrons Circle e-mail',
    passwordLabel: 'Password (leave empty)',
    note: 'Standard Ebooks’ feeds are for its Patrons Circle: your e-mail is the username and the password stays empty. The books are free to read.',
  },
];

export function presetOf(id: OpdsPresetId): OpdsPreset {
  return OPDS_PRESETS.find((p) => p.id === id) ?? (OPDS_PRESETS[0] as OpdsPreset);
}

/** The catalog address a preset makes from what was typed. `null` when something is missing. */
export function presetUrl(preset: OpdsPresetId, address: string, key = ''): string | null {
  const base = address.trim().replace(/\/+$/, '');
  switch (preset) {
    case 'standard':
      return STANDARD_EBOOKS_URL();
    case 'custom':
      return base || null;
    case 'calibre':
      return base ? `${base}/opds` : null;
    case 'komga':
      return base ? `${base}/opds/v1.2/catalog` : null;
    case 'kavita': {
      const k = key.trim().replace(/^\/+|\/+$/g, '');
      return base && k ? `${base}/api/opds/${k}` : null;
    }
  }
}

/** A message for the address field, or `null` when it can be saved. */
export function validateAddress(url: string | null): string | null {
  if (!url) return 'Enter the server’s address.';
  try {
    const u = new URL(url);
    if (u.protocol !== 'https:' && u.protocol !== 'http:')
      return 'An address starts with https:// or http://.';
  } catch {
    return 'That doesn’t look like an address.';
  }
  return null;
}

/** Kavita's address ends in the API key, which is a secret: shown as `…/api/opds/••••`. */
export function maskedUrl(url: string): string {
  return url.replace(/(\/api\/opds\/)[^/?#]+/, '$1••••');
}

/** "host · user" under a server's name. */
export function serverLine(s: { host: string; user: string; hasPassword: boolean }): string {
  return [s.host, s.user || null, s.user && !s.hasPassword ? 'no password saved' : null]
    .filter(Boolean)
    .join(' · ');
}

/** A rejection that means "sign in again": the server's page offers Edit server. */
export function isAuthError(e: unknown): boolean {
  return isApiError(e) && e.kind === 'Source' && e.message.startsWith(OPDS_AUTH_PREFIX);
}

/** A rejection that means the server (or the network) did not answer. */
export function isOffline(e: unknown): boolean {
  return isApiError(e) && (e.kind === 'Network' || e.kind === 'Timeout');
}

/** "Mira Tanaka and Jon Okafor", "A, B and 2 more". */
export function authorLine(authors: string[]): string {
  if (authors.length <= 1) return authors[0] ?? '';
  if (authors.length === 2) return `${authors[0]} and ${authors[1]}`;
  return `${authors[0]}, ${authors[1]} and ${authors.length - 2} more`;
}

/** Formats as one line: "EPUB · PDF". */
export function formatLine(formats: string[]): string {
  return formats.join(' · ');
}
