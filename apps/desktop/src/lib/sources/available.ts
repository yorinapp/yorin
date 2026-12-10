import type { AvailableSource } from './group';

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
