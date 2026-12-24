import { updateErrorsApi } from './index';
import type { UpdateErrors, UpdateScope, UpdateTarget } from './types';

const empty: UpdateErrors = { finishedAt: null, items: [] };

/** The failures of each scope's last update, reloaded when one finishes or a retry ends. */
class UpdateErrorsStore {
  scopes = $state<Record<UpdateScope, UpdateErrors>>({
    manga: empty,
    anime: empty,
    movies: empty,
    novels: empty,
  });
  #started = false;

  get(scope: UpdateScope): UpdateErrors {
    return this.scopes[scope];
  }

  async load(scope: UpdateScope) {
    try {
      this.scopes[scope] = await updateErrorsApi.list(scope);
    } catch {
      /* the screen keeps what it had */
    }
  }

  /** Starts listening for changes (once); the page calls it when it shows the banner. */
  init() {
    if (this.#started || typeof window === 'undefined') return;
    this.#started = true;
    void updateErrorsApi.onChanged((scope) => void this.load(scope));
  }

  async retry(scope: UpdateScope, targets: UpdateTarget[]) {
    this.scopes[scope] = await updateErrorsApi.retry(scope, targets);
  }
}

export const updateErrors = new UpdateErrorsStore();
