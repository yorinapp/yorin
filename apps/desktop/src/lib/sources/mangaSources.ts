import { api } from '$lib/api';
import type { SourceInfo } from '$lib/api/types';
import type { LangSource } from './languageGroups';

/** Installed manga sources as grouping reads them: each knows its repository; only APK ones keep their package. */
export async function mangaLangSources(list: SourceInfo[]): Promise<(LangSource & { source: SourceInfo })[]> {
  const exts = await api.extensions(false).catch(() => []);
  const repoOf = new Map(exts.map((e) => [e.pkg, e.repoUrl]));
  return list.map((s) => {
    // Suwayomi and the Yorin server run Mihon APKs.
    const apk = !!s.serverId || s.pkg.startsWith('mihon:');
    return {
      id: s.id,
      name: s.name,
      lang: s.isLocal ? '' : s.lang,
      pkg: apk ? s.pkg : null,
      repo: s.serverId || repoOf.get(s.pkg) || s.pkg,
      source: s,
    };
  });
}
