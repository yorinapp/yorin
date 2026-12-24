import type { EngineView, HostPrefs, ServerExtension, ServerRepo, ServerView } from './types';

/** "about 210 MB" from bytes; null when the size is unknown. */
export function aboutSize(bytes: number): string | null {
  if (!(bytes > 0)) return null;
  const mb = bytes / 1_048_576;
  if (mb >= 1000) return `about ${(mb / 1024).toFixed(1)} GB`;
  return `about ${Math.round(mb / 10) * 10 || Math.round(mb)} MB`;
}

/** What switching on downloads, with the engines chosen: the server plus Suwayomi when Mihon is on. */
export function downloadTotal(
  v: Pick<ServerView, 'downloadBytes' | 'suwayomiBytes'>,
  mihon: boolean,
): number {
  if (!(v.downloadBytes > 0)) return 0;
  return v.downloadBytes + (mihon ? v.suwayomiBytes : 0);
}

/** The status line under "Yorin server" in the first card. */
export function statusLine(v: ServerView): string {
  const p = v.prefs;
  switch (v.phase) {
    case 'off':
      return 'Off';
    case 'downloading': {
      const pct = v.total ? Math.min(100, Math.round((v.downloaded / v.total) * 100)) : null;
      return pct == null ? 'Downloading the Yorin server…' : `Downloading the Yorin server · ${pct}%`;
    }
    case 'starting':
      return v.restarts > 0 ? `Restarting (attempt ${v.restarts})…` : 'Starting…';
    case 'running':
      return `Running · port ${p.port}`;
    case 'failed':
      return 'Stopped';
  }
}

/** The headline of the failed card, and the engine rows' status words. */
export function engineStatusLabel(e: EngineView): string {
  switch (e.status) {
    case 'running':
      return 'Running';
    case 'starting':
      return 'Starting…';
    case 'failed':
      return 'Failed';
    case 'stopped':
      return 'Stopped';
    case 'off':
      return 'Off';
  }
}

/** A port typed in the field: a whole number from 1024 to 65535, else null. */
export function parsePort(text: string): number | null {
  const t = text.trim();
  if (!/^\d{1,5}$/.test(t)) return null;
  const n = Number(t);
  return n >= 1024 && n <= 65535 ? n : null;
}

export const portHint = 'A port from 1024 to 65535.';

export function accessLabel(a: HostPrefs['access']): string {
  return a === 'network' ? 'Share on my network' : 'This computer only';
}

/** A server repository's extensions in the page's order: updates, installed, then the ones to get. */
export function repoSections(
  extensions: ServerExtension[],
  query = '',
): { label: string; list: ServerExtension[] }[] {
  const q = query.trim().toLowerCase();
  const shown = extensions.filter(
    (e) => !q || e.name.toLowerCase().includes(q) || (e.language ?? '').toLowerCase().includes(q),
  );
  return [
    { label: 'Updates', list: shown.filter((e) => e.installed && e.hasUpdate) },
    { label: 'Installed', list: shown.filter((e) => e.installed && !e.hasUpdate) },
    { label: 'Available', list: shown.filter((e) => !e.installed) },
  ].filter((s) => s.list.length > 0);
}

/** The CloudStream extensions with a "Use for other titles" switch: installed ones the engine reports the setting for. */
export const otherTitlesExtensions = (repos: readonly ServerRepo[]): ServerExtension[] =>
  repos
    .filter((r) => r.family === 'cloudstream')
    .flatMap((r) => r.extensions)
    .filter((e) => e.installed && typeof e.useForOtherTitles === 'boolean');

/** The main switch is on when every one of them is on (turning it flips all of them). */
export const otherTitlesAllOn = (list: readonly ServerExtension[]): boolean =>
  list.length > 0 && list.every((e) => e.useForOtherTitles === true);
