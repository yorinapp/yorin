import { LookupQueue } from './coverQueue';
import { novelsApi } from './index';

/**
 * "Covers: Catalog first" for grid cards (`docs/NOVELS_PLAN.md`, "Details from catalogs"). Sources on the default
 * ("Source") never cause a lookup. For the others a card asks when it scrolls into view; two lookups at most run at a
 * time and each novel is asked once. Until the catalog cover arrives the card keeps the plugin's cover.
 */
class Covers {
  /** Source ids set to "Catalog first". */
  modes = $state<string[]>([]);
  /** novel id to catalog cover (null: no match). */
  found = $state<Record<number, string | null>>({});
  /** Catalog covers that failed to load: the card goes back to the plugin's. */
  failed = $state<Record<number, true>>({});
  private loaded = false;
  private queue = new LookupQueue<string | null>(
    (key) => novelsApi.catalogCover(Number(key)),
    (key, v) => (this.found[Number(key)] = v),
    2,
  );

  async load() {
    if (this.loaded) return;
    this.loaded = true;
    this.modes = await novelsApi.coverModes().catch(() => []);
  }

  catalogFirst(sourceId: string) {
    return this.modes.includes(sourceId);
  }

  async setMode(sourceId: string, catalogFirst: boolean) {
    await novelsApi.setCoverMode(sourceId, catalogFirst);
    this.modes = catalogFirst
      ? [...this.modes.filter((s) => s !== sourceId), sourceId]
      : this.modes.filter((s) => s !== sourceId);
    this.found = {};
    this.failed = {};
  }

  /** The cover to show for a card: the catalog's when its source is Catalog first and it has been found. */
  cover(novelId: number, sourceId: string, own: string | null): string | null {
    if (!this.catalogFirst(sourceId)) return own;
    if (this.failed[novelId]) return own;
    return this.found[novelId] ?? own;
  }

  /** A card's image failed: when it was the catalog cover, fall back to the plugin's. */
  fail(novelId: number, sourceId: string) {
    if (this.catalogFirst(sourceId) && this.found[novelId]) this.failed[novelId] = true;
  }

  /** The card became visible. */
  visible(novelId: number, sourceId: string) {
    if (this.catalogFirst(sourceId)) this.queue.ask(String(novelId));
  }
}

export const covers = new Covers();
