import { stremioImportApi } from './index';
import type { ImportSnapshot } from './api';

/** The core's latest import snapshot, kept in step through `stremio-import-changed`. */
class StremioImport {
  snap = $state<ImportSnapshot | null>(null);
  #started = false;

  /** Starts listening once; safe to call from every user. */
  init() {
    if (this.#started) return;
    this.#started = true;
    void stremioImportApi.onChanged((s) => (this.snap = s));
    void stremioImportApi.snapshot().then((s) => (this.snap ??= s));
  }
}

export const stremioImport = new StremioImport();
