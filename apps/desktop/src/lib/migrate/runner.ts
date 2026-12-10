import { api } from '$lib/api';
import { settings } from '$lib/settings/settings.svelte';
import type { BatchServices } from './batch.svelte';
import { summaryOf, type ChapterSummary } from './logic';

/** A title's chapters at its source, counted; null when the source can't be reached. */
export async function remoteSummary(mangaId: number): Promise<ChapterSummary | null> {
  try {
    return summaryOf(await api.remoteChapters(mangaId));
  } catch {
    return null;
  }
}

/** A library title's own chapters, counted. */
export async function currentSummary(mangaId: number): Promise<ChapterSummary | null> {
  try {
    return summaryOf((await api.chapters(mangaId)).map((c) => c.chapterNumber));
  } catch {
    return null;
  }
}

/** Moves or copies one title with the saved carry-over flags. Returns the target's id. */
export function migrateOne(fromId: number, toId: number, replace: boolean): Promise<number> {
  return api.migrateManga(fromId, toId, settings.value.migrateFlags, replace);
}

/** The batch's services over the core: each source's first page of results, the chapters of a match, the move. */
export function batchServices(): BatchServices {
  return {
    search: async (source, query) => (await api.search(source.id, 1, query, null)).mangas,
    chapters: remoteSummary,
    migrate: async (series, candidate) => {
      await migrateOne(series.id, candidate.id, settings.value.migrateReplace);
    },
  };
}
