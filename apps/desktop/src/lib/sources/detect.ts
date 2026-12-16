/**
 * "Search, or paste any link" (docs/sources-page.md): what a pasted link is. A pure function pinned by the shared
 * cases in `contracts/fixtures/sources/detect-cases.json` (same rules on every platform). The address alone tells most
 * kinds; a fetched body (fetched through the core, never by the webview) settles the ones that share an address shape
 * and wins over the address.
 */

export type LinkKind =
  | 'mangaRepo'
  | 'aidokuList'
  | 'mediaRepo'
  | 'novelRepo'
  | 'nuvioRepo'
  | 'skystreamRepo'
  | 'stremioAddon'
  | 'jellyfinServer'
  | 'opdsServer'
  | 'suwayomiServer'
  /** Aniyomi or Mihon extensions: Android code (Mihon's run in the Yorin server; `apkFamily` says whose). */
  | 'unsupported'
  | 'unknown';

/** Repositories with a pick list (an Aidoku list is handled like a repo). */
export const REPO_KINDS: readonly LinkKind[] = ['mangaRepo', 'aidokuList', 'mediaRepo', 'novelRepo'];
/** Nuvio and SkyStream repositories: one repo row with a provider count. */
export const PLUGIN_KINDS: readonly LinkKind[] = ['nuvioRepo', 'skystreamRepo'];
export const SERVER_KINDS: readonly LinkKind[] = ['jellyfinServer', 'opdsServer', 'suwayomiServer'];

/** True when the text is an address to look at (an http(s) link, or an add-on or CloudStream scheme), not a search. */
export function looksLikeLink(text: string): boolean {
  return /^(https?|stremios?|cloudstreamrepo):\/\/\S+$/i.test(text.trim());
}

/** `fetched` is the response text of the address (JSON or XML), when the caller has it. */
export function detectLink(url: string, fetched?: string | null): LinkKind {
  const raw = url.trim();
  if (/^stremios?:\/\//i.test(raw)) return 'stremioAddon';
  if (/^cloudstreamrepo:/i.test(raw)) return 'skystreamRepo';
  let u: URL;
  try {
    u = new URL(raw);
  } catch {
    return 'unknown';
  }
  if ((u.protocol !== 'http:' && u.protocol !== 'https:') || !u.hostname) return 'unknown';

  const parts = u.pathname.toLowerCase().split('/').filter(Boolean);
  if (parts[parts.length - 1] === 'index.pb' || isAniyomiRepository(parts)) return 'unsupported';

  const body = fetched?.trim();
  if (body) {
    const known = detectBody(body);
    if (known) return known;
  }
  return detectAddress(u, parts);
}

/** owner/repository[/…]: the repository's name says Aniyomi. */
const isAniyomiRepository = (parts: string[]) => !!parts[1]?.includes('aniyomi');

export type ApkFamily = 'mihon' | 'aniyomi';

/**
 * Whose extensions an `unsupported` link has: Aniyomi only by its own signs (a repository named after it, or an anime
 * extension package in `fetched`); anything else, `index.pb` and a `repo.json` with `index_v2` included, is Mihon's
 * (`apk` in detect-cases.json).
 */
export function apkFamily(url: string, fetched?: string | null): ApkFamily {
  let parts: string[] = [];
  try {
    parts = new URL(url.trim()).pathname.toLowerCase().split('/').filter(Boolean);
  } catch {
    /* not a web address: only the body can tell */
  }
  if (isAniyomiRepository(parts) || fetched?.includes('animeextension')) return 'aniyomi';
  return 'mihon';
}

function detectAddress(u: URL, parts: string[]): LinkKind {
  const file = parts[parts.length - 1] ?? '';
  const path = `/${parts.join('/')}`;
  switch (file) {
    case 'manifest.json':
      return 'stremioAddon';
    case 'index.min.json':
      return 'aidokuList';
    case 'media.json':
      return 'mediaRepo';
    case 'repo.json':
      return 'skystreamRepo';
    case 'plugins.json':
    case 'plugins.min.json':
      return 'novelRepo';
    case 'index.json':
      return 'mangaRepo';
  }
  if (/\.(cs3|sky)$/.test(file)) return 'skystreamRepo';
  if (parts.includes('opds')) return 'opdsServer';
  if (u.port === '4567' || path.endsWith('/api/graphql')) return 'suwayomiServer';
  if (u.port === '8096' || u.port === '8920' || /jellyfin|emby/i.test(u.hostname)) return 'jellyfinServer';
  return 'unknown';
}

type Obj = Record<string, unknown>;
const isObj = (v: unknown): v is Obj => !!v && typeof v === 'object' && !Array.isArray(v);

/** A Mihon `repo.json` (`index_v2`, or `meta` with a signing key) or a store index in JSON. */
function isMihonRepo(json: Obj): boolean {
  if ('index_v2' in json) return true;
  if (isObj(json.meta) && 'signingKeyFingerprint' in json.meta) return true;
  return 'signingKey' in json && ('extensionList' in json || 'extensionListUrl' in json);
}

/** What a fetched body shows on its own, or null when it settles nothing (the address then decides). */
function detectBody(body: string): LinkKind | null {
  if (/<feed[\s>]/i.test(body) && /opds/i.test(body)) return 'opdsServer';
  let json: unknown;
  try {
    json = JSON.parse(body);
  } catch {
    return null;
  }
  if (Array.isArray(json)) {
    const list = json.filter(isObj);
    const has = (...k: string[]) => list.some((o) => k.every((x) => x in o));
    if (has('pkg', 'apk')) return 'unsupported';
    if (list.some((o) => o.kind === 'media')) return 'mediaRepo';
    if (has('pkg', 'file')) return 'mangaRepo';
    if (has('internalName') || has('packageName') || has('apiVersion')) return 'skystreamRepo';
    if (has('id', 'url', 'site')) return 'novelRepo';
    return null;
  }
  if (!isObj(json)) return null;
  if ('scrapers' in json) return 'nuvioRepo';
  if (isMihonRepo(json)) return 'unsupported';
  if ('pluginLists' in json) return 'skystreamRepo';
  if (Array.isArray(json.sources)) {
    const sources = json.sources.filter(isObj);
    if (!sources.length || sources.some((s) => 'downloadURL' in s)) return 'aidokuList';
    if (sources.some((s) => Object.keys(s).some((k) => /script/i.test(k)))) return 'mediaRepo';
  }
  if ('id' in json && 'version' in json && 'name' in json && ('resources' in json || 'catalogs' in json)) {
    return 'stremioAddon';
  }
  if (
    (typeof json.ProductName === 'string' && /jellyfin|emby/i.test(json.ProductName)) ||
    ('ServerName' in json && 'Id' in json && 'Version' in json)
  ) {
    return 'jellyfinServer';
  }
  if ('publications' in json || 'navigation' in json || ('metadata' in json && 'links' in json)) {
    return 'opdsServer';
  }
  if (typeof json.name === 'string' && /suwayomi/i.test(json.name)) return 'suwayomiServer';
  return null;
}

/** The plain label of a kind, for the dialog's heading. */
export function kindLabel(kind: LinkKind): string {
  switch (kind) {
    case 'mangaRepo':
      return 'Manga repo';
    case 'mediaRepo':
      return 'Anime and movie repo';
    case 'novelRepo':
      return 'Book plugin repo';
    case 'nuvioRepo':
      return 'Nuvio repo';
    case 'skystreamRepo':
      return 'SkyStream repo';
    case 'aidokuList':
      return 'Aidoku source list';
    case 'stremioAddon':
      return 'Stremio add-on';
    case 'opdsServer':
      return 'OPDS book server';
    case 'jellyfinServer':
      return 'Jellyfin or Emby server';
    case 'suwayomiServer':
      return 'Suwayomi server';
    case 'unsupported':
      return 'Extensions Yorin cannot run';
    default:
      return 'Unknown link';
  }
}

/** The one plain line for a link that is none of these. */
export const UNKNOWN_LINK_LINE =
  'Yorin does not know this link. It takes repo links, Stremio add-on links, Aidoku lists, Nuvio and SkyStream plugin lists, and the address of a Jellyfin, Emby, Suwayomi or OPDS server.';
