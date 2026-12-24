import { api } from '$lib/api';
import type { ExtensionInfo } from '$lib/api/types';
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
