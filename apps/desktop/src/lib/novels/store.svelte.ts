import { errorText } from '$lib/api';
import { novelsApi } from './index';
import type { NovelCategory, NovelHistoryItem, NovelLibraryEntry, NovelUpdateItem } from './api';

/**
 * Shared Novels state: the library with its categories, and what Home shows (continue, new chapters). Loaded once and
 * reloaded whenever the core says anything changed.
 */
class NovelStore {
  entries = $state<NovelLibraryEntry[]>([]);
  categories = $state<NovelCategory[]>([]);
  history = $state<NovelHistoryItem[]>([]);
  updates = $state<NovelUpdateItem[]>([]);
  loaded = $state(false);
  error = $state<string | null>(null);
  #started = false;
  #pending: Promise<void> | null = null;

  init() {
    if (this.#started || typeof window === 'undefined') return;
    this.#started = true;
    void this.load();
    void novelsApi.onChanged(() => void this.load());
  }

  load(): Promise<void> {
    this.#pending ??= (async () => {
      try {
        const [entries, categories, history, updates] = await Promise.all([
          novelsApi.library(),
          novelsApi.categories(),
          novelsApi.history(30),
          novelsApi.updates(14, 30),
        ]);
        this.entries = entries;
        this.categories = categories;
        this.history = history;
        this.updates = updates;
        this.error = null;
      } catch (e) {
        this.error = errorText(e);
      } finally {
        this.loaded = true;
        this.#pending = null;
      }
    })();
    return this.#pending;
  }

  byId(id: number) {
    return this.entries.find((e) => e.id === id);
  }

  /** Library entries that still have unread chapters fetched since you last read. */
  get withNew() {
    return this.entries.filter((e) => e.newChapters > 0);
  }
}

export const novelStore = new NovelStore();
