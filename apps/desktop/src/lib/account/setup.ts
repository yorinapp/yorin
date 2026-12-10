/** Words and links for the setup dialog (`SetupDialog.svelte`); the reasons are the contract's (README, Setup). */
import type { SetupEntry, SetupStatus } from './types';

/** `repo`, `ext`, `media`, `plugin`, `nuvio`, `addon`, `server`, `source`, `langs`: a key's first segment. */
export function entryKind(key: string): string {
  const i = key.indexOf(':');
  return i < 0 ? key : key.slice(0, i);
}

export function entryIcon(key: string): string {
  switch (entryKind(key)) {
    case 'addon':
      return 'puzzle';
    case 'server':
      return 'server';
    case 'repo':
      return 'link';
    default:
      return 'layers';
  }
}

/** Which Sources view a row's fix lives in. */
function sourcesKind(key: string): string {
  const parts = key.split(':');
  if (parts[0] === 'server')
    return parts[1] === 'jellyfin' ? 'movies' : parts[1] === 'opds' ? 'novels' : 'manga';
  if (parts[0] === 'addon' || parts[0] === 'nuvio') return 'movies';
  if (parts[0] === 'plugin') return 'novels';
  return 'all';
}

/** What a "Needs you" row says, and the button that opens the right screen. */
export function needsLine(e: SetupEntry): string {
  switch (e.reason) {
    case 'secret':
      return 'Its link is private to the device that has it. Add it here.';
    case 'sign_in':
      return 'Sign in on this computer. Passwords stay on each device.';
    default:
      return e.message ?? 'Needs you';
  }
}

/** What a server row carries (never secrets): its kind, address and username, and the name it has in the account. */
export interface ServerDraft {
  server: string;
  url: string;
  user: string;
  name: string;
  /** The setup row's key, so the row can be set up right after the server is added. */
  key: string;
}

/** `server:<kind>:<url>|<user>` (the contract's key; `%25`, `%3A`, `%7C` stand for `%`, `:`, `|` in the user). */
export function serverDraft(key: string, name: string): ServerDraft | null {
  const m = /^server:([a-z0-9-]+):(.+)\|([^|]*)$/.exec(key);
  if (!m) return null;
  const [, server = '', url = '', escaped = ''] = m;
  const user = escaped.replace(/%3A/g, ':').replace(/%7C/g, '|').replace(/%25/g, '%');
  return { server, url, user, name: name === url ? '' : name, key };
}

/** The Sources link that opens the add-server form for a server row, filled in but for the credentials. */
export function signInHref(d: ServerDraft, kind: string): string {
  const q = new URLSearchParams({
    kind,
    signin: d.server,
    url: d.url,
    user: d.user,
    name: d.name,
    setup: d.key,
  });
  return `/sources?${q.toString()}`;
}

/** The draft in a Sources link (`signin`, `url`, `user`, `name`, `setup`), or null when the link has none. */
export function draftFromParams(p: Pick<URLSearchParams, 'get'>): ServerDraft | null {
  const server = p.get('signin');
  const url = p.get('url');
  if (!server || !url) return null;
  return { server, url, user: p.get('user') ?? '', name: p.get('name') ?? '', key: p.get('setup') ?? '' };
}

export function needsAction(e: SetupEntry): { label: string; href: string } | null {
  let href = `/sources?kind=${sourcesKind(e.key)}`;
  const draft = e.reason === 'sign_in' ? serverDraft(e.key, e.name) : null;
  if (draft) href = signInHref(draft, sourcesKind(e.key));
  switch (e.reason) {
    case 'secret':
      return { label: 'Add link', href };
    case 'sign_in':
      return { label: 'Sign in', href };
    default:
      return null;
  }
}

/** "Plugin repository · 385 providers" for a repository entry that holds back what comes from it; '' otherwise. */
export function dependentsLine(e: SetupEntry): string {
  const n = e.dependents ?? 0;
  if (!n || entryKind(e.key) !== 'repo') return '';
  const format = e.key.split(':')[1] ?? '';
  const [what, noun] =
    format === 'nuvio'
      ? ['Plugin repository', 'provider']
      : format === 'lnreader'
        ? ['Novel repository', 'plugin']
        : format === 'shiori' || format === 'zangetsu'
          ? ['Source repository', 'source']
          : ['Extension repository', 'extension'];
  return `${what} · ${n} ${noun}${n === 1 ? '' : 's'}`;
}

export function failedLine(e: SetupEntry): string {
  const group = dependentsLine(e);
  if (group) return `${group} · couldn't add: ${e.message ?? 'unknown error'}`;
  if (e.reason === 'invalid') return 'This item in your account is incomplete.';
  return e.message ?? "Couldn't set it up";
}

export function unavailableLine(e: SetupEntry): string {
  const group = dependentsLine(e);
  if (group) return `${group} · can't be added: ${e.message ?? 'not supported here'}`;
  if (e.reason === 'platform') {
    return e.key.includes('-apk:') ? 'Android extension' : 'This computer can’t run it';
  }
  return 'From a newer Yorin';
}

/** The Account row's line: "14 of 17 ready", or why there is nothing yet. */
export function setupSummary(st: SetupStatus | null): string {
  if (!st) return '';
  if (st.running) return 'Setting up…';
  const r = st.result;
  if (!r) return 'Shows after your next sync';
  const total = r.ready.length + r.needsYou.length + r.failed.length;
  return total ? `${r.ready.length} of ${total} ready` : 'Nothing to set up';
}
