import { api } from '$lib/api';
import type { ExtensionInfo } from '$lib/api/types';
import type { ShimPreview } from '$lib/ipc/bindings';
import { langName } from '$lib/manga/format';
import { mediaApi } from '$lib/media';
import type { MediaExtension } from '$lib/media/types';
import { novelsApi } from '$lib/novels';
import type { NovelPlugin } from '$lib/novels/api';
import type { AvailableItem } from './available';
import { mediaKinds, sameRepo } from './manage';

/** "English", "All languages". */
export const langLabel = (lang: string) =>
  !lang || ['all', 'multi'].includes(lang.toLowerCase()) ? 'All languages' : langName(lang);

const nameOf = (repos: { url: string; name: string }[], url: string) =>
  repos.find((r) => sameRepo(r.url, url))?.name || url.replace(/^https?:\/\//, '');

const meta = (lang: string, repo: string, version?: string) =>
  [langLabel(lang), version ? `v${version}` : '', `from ${repo}`].filter(Boolean).join(' · ');

/**
 * A repository card's line. `mine` is the repository's extensions; a Seanime marketplace also offers streaming and
 * torrent providers (`marketplaceAnime`), which count with them.
 */
export function repoCounts(mine: { installed?: boolean }[]): string {
  const installed = mine.filter((e) => e.installed).length;
  return `${installed} installed · ${mine.length - installed} available`;
}

/** Manga extensions as available sources (installed ones are marked; callers filter when they want to). */
export function mangaAvailable(
  exts: ExtensionInfo[],
  repos: { url: string; name: string }[],
): AvailableItem[] {
  return exts.map((e) => {
    const repoName = nameOf(repos, e.repoUrl);
    return {
      // A package can be offered by several repos (mirrors): the repo is part of the row's identity.
      id: `manga:${e.repoUrl}|${e.pkg}`,
      name: e.name,
      lang: e.lang,
      langs: e.sources.map((s) => s.lang),
      version: `v${e.versionName}`,
      installed: e.installed,
      runnable: true,
      updated: e.versionCode,
      kind: 'manga',
      iconUrl: e.iconUrl,
      nsfw: e.nsfw,
      repoUrl: e.repoUrl,
      repoName,
      meta: meta(e.lang, repoName),
      install: async () => void (await api.installExtension(e.pkg, e.repoUrl)),
    };
  });
}

/** Anime and Movies & TV sources; ones that need a newer Yorin are not runnable. */
export function mediaAvailable(
  exts: MediaExtension[],
  repos: { url: string; name: string }[],
): AvailableItem[] {
  return exts.map((e) => {
    const repoName = nameOf(repos, e.repoUrl);
    return {
      id: `media:${e.sourceId}`,
      name: e.name,
      lang: e.lang,
      installed: e.installed,
      version: e.versionName ? `v${e.versionName}` : '',
      runnable: e.supported,
      updated: Number.parseInt(e.versionName.replace(/\D+/g, ''), 10) || 0,
      kind: mediaKinds(e.types)[0] ?? 'anime',
      iconUrl: e.iconUrl,
      nsfw: e.nsfw,
      repoUrl: e.repoUrl,
      repoName,
      meta: meta(e.lang, repoName),
      install: async () => void (await mediaApi.installExtension(e.repoUrl, e.id)),
    };
  });
}

export function novelAvailable(
  plugins: NovelPlugin[],
  repos: { url: string; name: string }[],
): AvailableItem[] {
  return plugins.map((p) => {
    const repoName = nameOf(repos, p.repository);
    return {
      id: `novel:${p.pluginId}`,
      name: p.name,
      lang: p.lang,
      version: p.version ? `v${p.version}` : '',
      installed: p.installed,
      runnable: true,
      updated: 0,
      kind: 'novels',
      iconUrl: p.iconUrl,
      nsfw: false,
      repoUrl: p.repository,
      repoName,
      meta: meta(p.lang, repoName),
      install: async () => void (await novelsApi.installPlugin(p.repository, p.pluginId)),
    };
  });
}

const shimKind = (k: string) =>
  ({ manga: 'Manga source', anime: 'Anime source', torrent: 'Torrent source', novel: 'Novel source' })[k] ??
  'Not supported';

/** What a Paperback, Mana, Suwatte, Seanime or IReader address offers; `install` gets `kind:sourceId`. */
export function shimAvailable(p: ShimPreview, install: (id: string) => Promise<unknown>): AvailableItem[] {
  return p.entries.map((e) => ({
    id: `shim:${p.url}|${e.kind}:${e.sourceId}`,
    name: e.name,
    lang: e.lang,
    installed: e.installed,
    runnable: e.supported,
    reason: e.supported ? null : (e.reason ?? 'Not supported'),
    version: e.version ? `v${e.version}` : '',
    kind: e.kind === 'novel' ? 'novels' : e.kind === 'manga' ? 'manga' : 'anime',
    iconUrl: e.iconUrl ?? null,
    nsfw: e.nsfw,
    repoUrl: p.url,
    repoName: p.name,
    meta: shimKind(e.kind),
    install: async () => void (await install(`${e.kind}:${e.sourceId}`)),
  }));
}

/** A marketplace's streaming and torrent providers: the anime side of it (manga providers list with manga repos). */
export function marketplaceAnime(
  p: ShimPreview,
  install: (url: string, id: string) => Promise<unknown>,
): AvailableItem[] {
  const entries = p.entries.filter((e) => e.kind === 'anime' || e.kind === 'torrent');
  return shimAvailable({ ...p, entries }, (id) => install(p.url, id));
}
