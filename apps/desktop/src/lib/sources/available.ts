import { langLabel } from './builders';
import type { AvailableSource } from './group';
import { groupSources, isVisible, opens, pickDetail, visibleSources } from './languageGroups';

/** What a repo offers, in one shape for every kind of source: Get more, the Add dialog's pick list and the big-repo view. */
export type AvailableKind = 'manga' | 'anime' | 'movies' | 'novels';

export interface AvailableItem extends AvailableSource {
  kind: AvailableKind;
  iconUrl: string | null;
  nsfw: boolean;
  repoUrl: string;
  repoName: string;
  /** "English · from Example Repo" */
  meta: string;
  /** Every language the source has, when more than its `lang` says. */
  langs?: string[];
  /** "v1.4.12" */
  version?: string;
  /** Why it can't be installed. */
  reason?: string | null;
  /** Installs it (one request). Rejects with the core's error. */
  install: () => Promise<void>;
}

export const KIND_TAG: Record<AvailableKind, string> = {
  manga: 'MANGA',
  anime: 'ANIME',
  movies: 'MOVIES & TV',
  novels: 'NOVEL',
};

/** Progress of one row while many install in the background. */
export type InstallState = 'queued' | 'installing' | 'done' | 'failed';

/**
 * Installs `items` one after another, reporting each row's state. One failure doesn't stop the rest. Returns what
 * failed, with the core's message.
 */
export async function installMany(
  items: AvailableItem[],
  report: (id: string, state: InstallState) => void,
): Promise<{ item: AvailableItem; error: unknown }[]> {
  const failed: { item: AvailableItem; error: unknown }[] = [];
  for (const i of items) report(i.id, 'queued');
  for (const item of items) {
    report(item.id, 'installing');
    try {
      await item.install();
      report(item.id, 'done');
    } catch (error) {
      report(item.id, 'failed');
      failed.push({ item, error });
    }
  }
  return failed;
}

/**
 * One row per source (`languageGroups.ts`): items that are one source in several languages become one, which installs
 * the ones in your languages. A source with none of your languages is left out.
 */
export function mergeByLanguage(
  items: AvailableItem[],
  languages: string[],
  showEvery = false,
): AvailableItem[] {
  const groups = groupSources(
    items.map((item) => ({
      id: item.id,
      name: item.name,
      lang: item.lang,
      // A marketplace can offer a manga and an anime provider of one name: two sources.
      repo: `${item.repoUrl}|${item.kind}`,
      item,
    })),
  );
  return groups.flatMap((g) => {
    const members = g.all.map((x) => x.item);
    const langs = [...new Set(members.flatMap((i) => (i.langs?.length ? i.langs : [i.lang])))];
    const shown = members.filter((i) =>
      (i.langs?.length ? i.langs : [i.lang]).some((l) => isVisible(l, languages, showEvery)),
    );
    if (!shown.length) return [];
    const usable = shown.filter((i) => !i.reason);
    // The row is the member in the first of your languages.
    const pool = usable.length ? usable : shown;
    const first = opens(visibleSources(pool, languages, showEvery)) ?? pool[0]!;
    return [
      {
        ...first,
        name: g.name,
        langs,
        meta: [pickDetail(langs, langLabel), first.version, `from ${first.repoName}`]
          .filter(Boolean)
          .join(' · '),
        popular: members.some((i) => i.popular),
        nsfw: members.some((i) => i.nsfw),
        installed: usable.length > 0 && usable.every((i) => i.installed),
        install: async () => {
          for (const i of usable) if (!i.installed) await i.install();
        },
      },
    ];
  });
}
