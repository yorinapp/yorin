import type { ApiError } from './types';

const kinds = new Set([
  'Challenge',
  'Blocked',
  'Source',
  'Timeout',
  'Network',
  'NotFound',
  'Integrity',
  'Io',
  'Db',
  'Backup',
  'Settings',
  'Player',
]);

/** True for the tagged errors the core rejects with (see `ApiError`). */
export function isApiError(e: unknown): e is ApiError {
  return typeof e === 'object' && e !== null && kinds.has((e as { kind?: unknown }).kind as string);
}

/** The Cloudflare-style check behind an error, if that is what it is. */
export function challengeOf(e: unknown): { host: string; url: string } | null {
  return isApiError(e) && e.kind === 'Challenge' ? e.message : null;
}

/** The site's own refusal behind an error (Cloudflare's "Sorry, you have been blocked"): no check passes it. */
export function blockedOf(e: unknown): { host: string; url: string } | null {
  return isApiError(e) && e.kind === 'Blocked' ? e.message : null;
}

/** The text for a site's own block page (resilience contract: no check is offered for it). */
export const BLOCKED_TEXT =
  'This site blocks the app on your network. Try DNS over HTTPS or another network.';

/** A sentence for a toast or an inline error. */
export function errorText(e: unknown): string {
  if (isApiError(e)) {
    if (e.kind === 'Challenge') return `${e.message.host} wants you to confirm you're human`;
    if (e.kind === 'Blocked') return BLOCKED_TEXT;
    return e.message;
  }
  if (e instanceof Error) return e.message;
  return String(e);
}
