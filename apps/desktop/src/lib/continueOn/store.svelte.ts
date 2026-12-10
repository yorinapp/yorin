import { goto } from '$app/navigation';
import { errorText } from '$lib/api';
import { account } from '$lib/account/store.svelte';
import type { ContinueCard, ContinueOnTarget } from '$lib/ipc/bindings';
import { readerHref, mangaHref } from '$lib/manga/stores.svelte';
import { mediaHref, pressHref } from '$lib/media/format';
import type { MediaKind } from '$lib/media/types';
import { ui } from '$lib/stores/ui.svelte';
import { continueOnApi } from './api';
import { showsContinueOn } from './format';

/** The "Continue on" cards of Home, and what tapping one does. */
class ContinueOnStore {
  cards = $state<ContinueCard[]>([]);
  /** When `cards` were read (this clock): the running clock of a playing video continues from it. */
  readAt = $state(Date.now());
  /** The card whose source isn't installed here: the sheet shows while it is set. */
  missing = $state<Extract<ContinueOnTarget, { kind: 'missingSource' }> | null>(null);
  #started = false;
  #busy = false;

  start() {
    if (this.#started) return;
    this.#started = true;
    void continueOnApi.onChanged(() => void this.refresh());
    // Signing in or out (and the beta switch) changes whether there is anything to show.
    $effect.root(() => {
      $effect(() => {
        void account.active;
        void account.status?.continueOnShow;
        void this.refresh();
      });
    });
  }

  async refresh() {
    if (!showsContinueOn(account.active, account.status)) {
      this.cards = [];
      return;
    }
    try {
      const cards = await continueOnApi.cards();
      this.readAt = Date.now();
      this.cards = cards;
    } catch {
      // Silent: the row is a convenience, never an error.
    }
  }

  async dismiss(card: ContinueCard) {
    this.cards = this.cards.filter((c) => c.deviceId !== card.deviceId);
    await continueOnApi.dismiss(card).catch(() => {});
  }

  /** Resumes the card here, or opens its title page. */
  async open(card: ContinueCard, resume = true) {
    if (this.#busy) return;
    this.#busy = true;
    try {
      const target = await continueOnApi.open(card, resume);
      this.go(target);
    } catch (e) {
      ui.toast({ title: "Couldn't continue that", detail: errorText(e), tone: 'danger' });
    } finally {
      this.#busy = false;
    }
  }

  go(target: ContinueOnTarget) {
    switch (target.kind) {
      case 'reader':
        return void goto(readerHref(target.mangaId, target.chapterId));
      case 'watch':
        if (target.note) ui.toast({ title: target.note }, 6000);
        return void goto(pressHref(target.episodeId, target.mediaId));
      case 'manga':
        return void goto(mangaHref(target.mangaId));
      case 'media':
        if (target.note) ui.toast({ title: target.note }, 6000);
        return void goto(mediaHref(target.mediaKind as MediaKind, target.mediaId));
      case 'search':
        return void goto(`/search?q=${encodeURIComponent(target.query)}&scope=${target.scope}`);
      case 'missingSource':
        this.missing = target;
    }
  }
}

export const continueOn = new ContinueOnStore();
