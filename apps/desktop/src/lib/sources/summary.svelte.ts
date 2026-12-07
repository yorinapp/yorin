import { api } from '$lib/api';
import { mediaApi } from '$lib/media';
import { serversApi } from '$lib/media/servers';
import { sharesApi } from '$lib/media/shares';
import { suwayomiApi } from '$lib/media/suwayomi';
import { sourceTotals } from './manage';

/** What the sidebar's one Sources item shows: how many sources and servers there are, and how many have updates. */
export type SourceSummary = { sources: number; servers: number; updates: number };

class SourceSummaryStore {
  value = $state<SourceSummary | null>(null);
  #loading: Promise<void> | null = null;

  /** Loads once (the sidebar); Manage sources calls `set` with what it already has after each change. */
  load(): Promise<void> {
    this.#loading ??= this.refresh();
    return this.#loading;
  }

  async refresh() {
    const [manga, media, addons, swy, servers, shares] = await Promise.all([
      api.extensions(false).catch(() => []),
      mediaApi.extensions(false).catch(() => []),
      mediaApi.addons().catch(() => []),
      suwayomiApi.list().catch(() => []),
      serversApi.list().catch(() => []),
      sharesApi.list().catch(() => []),
    ]);
    this.set(sourceTotals([...manga, ...media], addons.length, swy.length + servers.length + shares.length));
  }

  set(v: SourceSummary) {
    this.value = v;
  }
}

export const sourceSummary = new SourceSummaryStore();
