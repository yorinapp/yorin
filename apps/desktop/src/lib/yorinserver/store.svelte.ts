import { errorText } from '$lib/api';
import { yorinServerApi } from './index';
import type { HostPatch, ServerView } from './types';

/**
 * The Yorin server's state for the screens (Settings › Yorin server, Sources). One subscription to the core's change
 * event while any screen has it started; every action returns the new view.
 */
class YorinServerStore {
  view = $state<ServerView | null>(null);
  error = $state<string | null>(null);
  busy = $state(false);
  #users = 0;
  #off: (() => void) | null = null;

  /** Starts following the server; call the returned function when the screen goes away. */
  follow(): () => void {
    this.#users++;
    if (this.#users === 1) {
      void yorinServerApi.status().then((v) => (this.view = v));
      void yorinServerApi
        .onChange((v) => (this.view = v))
        .then((off) => {
          if (this.#users === 0) off();
          else this.#off = off;
        });
    }
    return () => {
      this.#users--;
      if (this.#users === 0) {
        this.#off?.();
        this.#off = null;
      }
    };
  }

  async #run(fn: () => Promise<ServerView>): Promise<boolean> {
    this.busy = true;
    this.error = null;
    try {
      this.view = await fn();
      return true;
    } catch (e) {
      this.error = errorText(e);
      return false;
    } finally {
      this.busy = false;
    }
  }

  setEnabled = (on: boolean) => this.#run(() => yorinServerApi.setEnabled(on));
  configure = (patch: HostPatch) => this.#run(() => yorinServerApi.configure(patch));
  retry = () => this.#run(() => yorinServerApi.retry());
  resetToken = () => this.#run(() => yorinServerApi.resetToken());
}

export const yorinServer = new YorinServerStore();
