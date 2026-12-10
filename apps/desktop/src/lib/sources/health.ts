/**
 * Health in words on every row (docs/sources-page.md). It comes from data the app already has (a broken script, an
 * update, an unreachable server, a repo that is not signed); nothing new is measured. `slow` stays false until a
 * source reports it.
 */

export type HealthTone = 'ok' | 'warn' | 'bad' | 'info';
export type HealthAction = 'update' | 'reinstall' | 'open-site' | 'retry' | 'add-link' | 'sign-in' | null;

export interface HealthInput {
  /** An installed script that can't run, with the reason. */
  broken?: string | null;
  hasUpdate?: boolean;
  /** The repo is not signed (Zangetsu without a hash, or an extension marked Unverified). */
  unverified?: boolean;
  /** A server that did not answer. */
  unreachable?: boolean;
  /** A server whose sign-in is gone. */
  signedOut?: boolean;
  /** An add-on restored without its private link. */
  needsLink?: boolean;
  slow?: boolean;
  /** The source's own site, for "Open site". */
  siteUrl?: string | null;
}

export interface Health {
  tone: HealthTone;
  /** Working, Update ready, Not loading, Slow lately, Can't reach it, Needs its private link, Unverified repo. */
  label: string;
  /** The reason in a few words ("site asked for a check"). */
  detail: string | null;
  action: HealthAction;
  actionLabel: string | null;
}

const challenge = /check|challenge|cloudflare|captcha|verify|403|blocked/i;

export function health(s: HealthInput): Health {
  const h = (
    tone: HealthTone,
    label: string,
    action: HealthAction = null,
    actionLabel: string | null = null,
    detail: string | null = null,
  ): Health => ({ tone, label, detail, action, actionLabel });
  if (s.signedOut) return h('warn', 'Signed out', 'sign-in', 'Sign in');
  if (s.unreachable) return h('bad', "Can't reach it", 'retry', 'Retry');
  if (s.needsLink) return h('warn', 'Needs its private link', 'add-link', 'Add link');
  if (s.broken) {
    const site = !!s.siteUrl && challenge.test(s.broken);
    return h(
      'bad',
      'Not loading',
      site ? 'open-site' : 'reinstall',
      site ? 'Open site' : 'Reinstall',
      site ? 'site asked for a check' : short(s.broken),
    );
  }
  if (s.hasUpdate) return h('info', 'Update ready', 'update', 'Update');
  if (s.unverified) return h('warn', 'Unverified repo');
  if (s.slow) return h('warn', 'Slow lately');
  return h('ok', 'Working');
}

function short(reason: string): string {
  const first = reason.split(/[.:\n]/)[0]?.trim() ?? reason;
  return first.length > 48 ? `${first.slice(0, 45)}…` : first;
}

/** "all working but 1" for the page's subtitle. */
export function healthSummary(rows: { health: Health }[]): string {
  const bad = rows.filter((r) => r.health.tone === 'bad' || r.health.tone === 'warn').length;
  if (!rows.length) return '';
  if (!bad) return 'all working';
  return bad === rows.length ? `${bad} need a look` : `all working but ${bad}`;
}
