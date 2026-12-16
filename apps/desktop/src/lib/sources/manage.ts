import type { ExtensionInfo, LibraryEntry, Repo } from '$lib/api/types';
import type {
  MediaExtension,
  MediaLibraryEntry,
  MediaRepo,
  PluginRepo,
  StremioAddon,
} from '$lib/media/types';

/**
 * The Manage sources page (iOS and Android have the same concept): per library kind, the repositories, the
 * installed sources, Stremio add-ons, plugins, servers and what is still available, each removable. This file is the logic
 * the page draws from: grouping by kind, which installed sources came from which repo, search, how many
 * library titles use a source, and the removal plan with its wording.
 */

export type ManageKind = 'manga' | 'anime' | 'movies';
export type ItemType = 'repo' | 'source' | 'addon' | 'server';
/**
 * Where an item lives: manga (JS / Aidoku extensions) and media (anime / Movies & TV sources) keep separate repos
 * and sources; `plugin` is a Nuvio / SkyStream plugin repository; servers are `suwayomi` (manga sources from
 * Android extensions), `jellyfin` (Jellyfin and Emby) or `share` (a WebDAV shared folder).
 */
export type Domain =
  'manga' | 'media' | 'plugin' | 'serverRepo' | 'suwayomi' | 'jellyfin' | 'share' | 'novel' | 'opds';

/** One removable row: a repository, an installed source, a Stremio add-on or a server. */
export interface ManageItem {
  /** Unique on the page: `<type>:<domain>:<id>`. */
  key: string;
  type: ItemType;
  domain: Domain;
  /** Repo URL, manga extension package, media source id, add-on key, or server id. */
  id: string;
  name: string;
  /** Sources: the repo they were installed from ('' when unknown). */
  repoUrl: string;
}

export const itemKey = (type: ItemType, domain: Domain, id: string) => `${type}:${domain}:${id}`;

export function repoItem(domain: Domain, r: Repo | MediaRepo): ManageItem {
  return {
    key: itemKey('repo', domain, r.url),
    type: 'repo',
    domain,
    id: r.url,
    name: r.name || r.url,
    repoUrl: r.url,
  };
}

export function mangaSourceItem(e: ExtensionInfo): ManageItem {
  return {
    key: itemKey('source', 'manga', e.pkg),
    type: 'source',
    domain: 'manga',
    id: e.pkg,
    name: e.name,
    repoUrl: e.repoUrl,
  };
}

export function mediaSourceItem(e: MediaExtension): ManageItem {
  return {
    key: itemKey('source', 'media', e.sourceId),
    type: 'source',
    domain: 'media',
    id: e.sourceId,
    name: e.name,
    repoUrl: e.repoUrl,
  };
}

export function pluginRepoItem(r: PluginRepo): ManageItem {
  return {
    key: itemKey('repo', 'plugin', r.url),
    type: 'repo',
    domain: 'plugin',
    id: r.url,
    name: r.name,
    repoUrl: r.url,
  };
}

/** A repository the Yorin server runs (CloudStream or Aniyomi); `id` is `<family>|<url>`. */
export function serverRepoItem(family: string, url: string, name: string): ManageItem {
  const id = `${family}|${url}`;
  return {
    key: itemKey('repo', 'serverRepo', id),
    type: 'repo',
    domain: 'serverRepo',
    id,
    name: name || url,
    repoUrl: url,
  };
}

export function serverItem(
  domain: 'suwayomi' | 'jellyfin' | 'share' | 'opds',
  id: string,
  name: string,
): ManageItem {
  return { key: itemKey('server', domain, id), type: 'server', domain, id, name, repoUrl: '' };
}

/** An installed novel plugin (`id` is its source id) and the novel plugin repositories. */
export function novelSourceItem(id: string, name: string, repoUrl = ''): ManageItem {
  return { key: itemKey('source', 'novel', id), type: 'source', domain: 'novel', id, name, repoUrl };
}

export function novelRepoItem(url: string, name: string): ManageItem {
  return {
    key: itemKey('repo', 'novel', url),
    type: 'repo',
    domain: 'novel',
    id: url,
    name: name || url,
    repoUrl: url,
  };
}

export function addonItem(a: StremioAddon): ManageItem {
  return {
    key: itemKey('addon', 'media', a.key),
    type: 'addon',
    domain: 'media',
    id: a.key,
    name: a.name,
    repoUrl: '',
  };
}

// ── Grouping ──────────────────────────────────────────────────────────────────────────────────

/** Which tabs a media source belongs to, from the types its repo declares. Unknown or none → both. */
export function mediaKinds(types: string[]): ManageKind[] {
  const t = types.map((x) => x.toLowerCase());
  const anime = t.some((x) => x === 'anime');
  const movies = t.some((x) => ['movie', 'movies', 'tv', 'series', 'show', 'shows'].includes(x));
  if (anime && movies) return ['anime', 'movies'];
  if (anime) return ['anime'];
  if (movies) return ['movies'];
  return ['anime', 'movies'];
}

export const forKind = (e: MediaExtension, kind: ManageKind) =>
  kind !== 'manga' && mediaKinds(e.types).includes(kind);

/** Add-ons, plugins and media servers serve anime and Movies & TV alike: listed on both, never on Manga. */
export function addonsFor(addons: StremioAddon[], kind: ManageKind): StremioAddon[] {
  return kind === 'manga' ? [] : addons;
}

/** Repo URLs compare without surrounding spaces or trailing slashes, and with a lower-case scheme and host. */
export function normalizeUrl(url: string): string {
  const v = url.trim().replace(/\/+$/, '');
  try {
    const u = new URL(v);
    return `${u.protocol}//${u.host}${u.pathname.replace(/\/+$/, '')}${u.search}`;
  } catch {
    return v;
  }
}

export const sameRepo = (a: string, b: string) => !!a && !!b && normalizeUrl(a) === normalizeUrl(b);

/** The installed sources that came from this repo. */
export function sourcesOfRepo(repoUrl: string, installed: ManageItem[]): ManageItem[] {
  return installed.filter((s) => s.type === 'source' && sameRepo(s.repoUrl, repoUrl));
}

/** True when an installed source's repo is no longer added ("Repo removed"). */
export function isOrphan(repoUrl: string, repos: { url: string }[]): boolean {
  return !!repoUrl && !repos.some((r) => sameRepo(r.url, repoUrl));
}

/** Search: every word of the query must appear in one of the fields (case- and accent-insensitive). */
export function matches(query: string, ...fields: (string | null | undefined)[]): boolean {
  const fold = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
  const words = fold(query).split(/\s+/).filter(Boolean);
  if (!words.length) return true;
  const hay = fold(fields.filter(Boolean).join(' '));
  return words.every((w) => hay.includes(w));
}

// ── Library titles per source ─────────────────────────────────────────────────────────────────

/** Library titles per manga extension package (an extension can hold several sources). */
export function mangaTitleCounts(entries: LibraryEntry[], exts: ExtensionInfo[]): Map<string, number> {
  const pkgOf = new Map<string, string>();
  for (const e of exts) for (const s of e.sources) pkgOf.set(s.id, e.pkg);
  const out = new Map<string, number>();
  for (const l of entries) {
    const pkg = pkgOf.get(l.sourceId);
    if (pkg) out.set(pkg, (out.get(pkg) ?? 0) + 1);
  }
  return out;
}

/** Library titles per media source id (installed sources, media servers and shared folders alike). */
export function mediaTitleCounts(entries: MediaLibraryEntry[]): Map<string, number> {
  const out = new Map<string, number>();
  for (const l of entries) if (l.sourceId) out.set(l.sourceId, (out.get(l.sourceId) ?? 0) + 1);
  return out;
}

/** Library titles per Suwayomi server: the titles of every source it serves. */
export function suwayomiTitleCounts(
  entries: LibraryEntry[],
  servers: { serverId: string; sources: { id: string }[] }[],
): Map<string, number> {
  const serverOf = new Map<string, string>();
  for (const sv of servers) for (const s of sv.sources) serverOf.set(s.id, sv.serverId);
  const out = new Map<string, number>();
  for (const l of entries) {
    const id = serverOf.get(l.sourceId);
    if (id) out.set(id, (out.get(id) ?? 0) + 1);
  }
  return out;
}

// ── Removal ───────────────────────────────────────────────────────────────────────────────────

export interface RemovalPlan {
  repos: ManageItem[];
  /** Selected sources, plus the selected repos' sources when `alsoRepoSources` (no duplicates). */
  sources: ManageItem[];
  addons: ManageItem[];
  /** Suwayomi servers, media servers and shared folders: forgotten with their sign-in, sources go with them. */
  servers: ManageItem[];
  /** Installed sources the selected repos brought in that weren't selected themselves. */
  repoSourceCount: number;
  /** Library titles from a source or server being removed (they stay in the library). */
  titles: number;
  /** How many things the user picked (the plan can be bigger: a repo's sources). */
  selectedCount: number;
}

/**
 * What removing `selected` does. `installed` is every installed source on the page (both domains);
 * `titleCounts` maps a source or server item key to its library titles.
 */
export function planRemoval(
  selected: ManageItem[],
  installed: ManageItem[],
  alsoRepoSources: boolean,
  titleCounts: Map<string, number> = new Map(),
): RemovalPlan {
  const uniq = <T extends ManageItem>(list: T[]) => [...new Map(list.map((i) => [i.key, i])).values()];
  const repos = uniq(selected.filter((i) => i.type === 'repo'));
  const picked = uniq(selected.filter((i) => i.type === 'source'));
  const addons = uniq(selected.filter((i) => i.type === 'addon'));
  const servers = uniq(selected.filter((i) => i.type === 'server'));
  const pickedKeys = new Set(picked.map((s) => s.key));
  const fromRepos = uniq(
    repos.flatMap((r) =>
      sourcesOfRepo(
        r.id,
        installed.filter((s) => s.domain === r.domain),
      ),
    ),
  ).filter((s) => !pickedKeys.has(s.key));
  const sources = alsoRepoSources ? [...picked, ...fromRepos] : picked;
  const titles = [...sources, ...servers].reduce((n, s) => n + (titleCounts.get(s.key) ?? 0), 0);
  return {
    repos,
    sources,
    addons,
    servers,
    repoSourceCount: fromRepos.length,
    titles,
    selectedCount: repos.length + picked.length + addons.length + servers.length,
  };
}

export const planSize = (p: RemovalPlan) =>
  p.repos.length + p.sources.length + p.addons.length + p.servers.length;

const plural = (n: number, one: string, many = `${one}s`) => `${n} ${n === 1 ? one : many}`;

/** The confirmation's title, message and button. */
export function describeRemoval(p: RemovalPlan): { title: string; message: string; confirm: string } {
  const parts: string[] = [];
  if (p.repos.length) parts.push(plural(p.repos.length, 'repository', 'repositories'));
  if (p.sources.length) parts.push(plural(p.sources.length, 'source'));
  if (p.addons.length) parts.push(plural(p.addons.length, 'add-on'));
  if (p.servers.length) parts.push(plural(p.servers.length, 'server'));
  const only =
    p.selectedCount === 1 ? (p.repos[0] ?? p.sources[0] ?? p.addons[0] ?? p.servers[0]) : undefined;
  const title = only ? `Remove ${only.name}?` : `Remove ${parts.join(', ')}?`;
  const lines: string[] = [];
  if (p.repos.length && !p.sources.length && p.repoSourceCount) {
    lines.push(
      `${p.repoSourceCount === 1 ? 'Its installed source stays' : 'Their installed sources stay'} installed.`,
    );
  }
  if (p.servers.length) {
    lines.push(
      `Yorin forgets ${p.servers.length === 1 ? 'the server and its sign-in' : 'the servers and their sign-ins'}, and ${p.servers.length === 1 ? 'its' : 'their'} sources leave your lists.`,
    );
  }
  if (p.repos.some((r) => r.domain === 'plugin')) lines.push('Its providers stop finding streams.');
  if (p.titles) {
    const what = p.servers.length && !p.sources.length ? 'server' : 'source';
    const one = p.sources.length + p.servers.length === 1;
    lines.push(
      `${plural(p.titles, 'title')} in your library ${p.titles === 1 ? 'comes' : 'come'} from ${
        one ? `this ${what}` : `these ${what}s`
      }. ${p.titles === 1 ? 'It stays' : 'They stay'} in your library, but can't be updated until you ${
        what === 'server' ? 'add the server' : 'install the source'
      } again.`,
    );
  } else if (p.sources.length || p.addons.length || p.servers.length) {
    lines.push('Titles in your library stay.');
  }
  return {
    title,
    message: lines.join(' '),
    confirm: only ? 'Remove' : `Remove ${planSize(p)}`,
  };
}

export interface RemovalOps {
  removeRepo(item: ManageItem): Promise<void>;
  removeSource(item: ManageItem): Promise<void>;
  removeAddon(item: ManageItem): Promise<void>;
  removeServer(item: ManageItem): Promise<void>;
}

export interface RemovalResult {
  removed: ManageItem[];
  failed: { item: ManageItem; error: unknown }[];
}

/** Runs a plan: sources first, then add-ons, servers, then repos. One failure doesn't stop the rest. */
export async function runRemoval(p: RemovalPlan, ops: RemovalOps): Promise<RemovalResult> {
  const result: RemovalResult = { removed: [], failed: [] };
  const steps: [ManageItem[], (i: ManageItem) => Promise<void>][] = [
    [p.sources, (i) => ops.removeSource(i)],
    [p.addons, (i) => ops.removeAddon(i)],
    [p.servers, (i) => ops.removeServer(i)],
    [p.repos, (i) => ops.removeRepo(i)],
  ];
  for (const [items, op] of steps) {
    for (const item of items) {
      try {
        await op(item);
        result.removed.push(item);
      } catch (error) {
        result.failed.push({ item, error });
      }
    }
  }
  return result;
}

// ── Adding a repo ─────────────────────────────────────────────────────────────────────────────

/** Why a repo address can't be added, or null. Manga repos must point at their index (.json). */
export function validateRepoUrl(url: string, existing: { url: string }[], needJson: boolean): string | null {
  const v = url.trim();
  if (!v) return 'Paste the address of a repo’s index.json.';
  let u: URL;
  try {
    u = new URL(v);
  } catch {
    return 'That doesn’t look like a web address.';
  }
  if (u.protocol !== 'https:' && u.protocol !== 'http:') return 'Repo addresses start with https://.';
  if (needJson && !/\.json$/i.test(u.pathname)) return 'Point at the repo’s index file (ending in .json).';
  if (existing.some((r) => sameRepo(r.url, v))) return 'This repo is already added.';
  return null;
}

// ── Tabs and totals ───────────────────────────────────────────────────────────────────────────

/** The page's tabs: every section together (the sidebar's one Sources item opens it), or one library kind. */
export type ManageTab = ManageKind | 'all' | 'novels' | 'books';

/** `?kind=` as a tab; anything else is null (the page then opens on All). */
export const asTab = (v: string | null): ManageTab | null =>
  v === 'all' || v === 'manga' || v === 'anime' || v === 'movies' || v === 'novels' || v === 'books'
    ? v
    : null;

/** The sections an item serves, for its dots on the All tab: media repos, add-ons, plugins and servers serve both videos. */
export function sectionsOf(domain: Domain, types: string[] = []): ManageKind[] {
  if (domain === 'manga' || domain === 'suwayomi') return ['manga'];
  if (domain === 'novel' || domain === 'opds') return [];
  if (domain === 'jellyfin' || domain === 'share') return ['anime', 'movies'];
  return types.length ? mediaKinds(types) : ['anime', 'movies'];
}

/** The sidebar's Sources item: installed sources and add-ons, servers, and installed sources with an update. */
export function sourceTotals(
  exts: { installed: boolean; hasUpdate: boolean }[],
  addons: number,
  servers: number,
): { sources: number; servers: number; updates: number } {
  const installed = exts.filter((e) => e.installed);
  return {
    sources: installed.length + addons,
    servers,
    updates: installed.filter((e) => e.hasUpdate).length,
  };
}
