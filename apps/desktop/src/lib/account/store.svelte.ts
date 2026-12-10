import { goto } from '$app/navigation';
import { errorText } from '$lib/api';
import { isTauri, platform } from '$lib/platform';
import { settings } from '$lib/settings/settings.svelte';
import { ui } from '$lib/stores/ui.svelte';
import { accountSetup } from '$lib/sources/account.svelte';
import { remoteImg } from './format';
import { accountApi } from './index';
import type {
  AccountStatus,
  Activity,
  Friend,
  Recommendation,
  SetupNotice,
  SetupStatus,
  SharedItem,
} from './types';

/** The account as the UI sees it: status, and the friends, inbox and feed while signed in. */
class AccountStore {
  status = $state<AccountStatus | null>(null);
  friends = $state<Friend[]>([]);
  inbox = $state<Recommendation[]>([]);
  feed = $state<Activity[]>([]);
  socialLoading = $state(false);
  socialError = $state<string | null>(null);
  /** A `yorin://login` code waiting for the user to approve or decline. */
  approveCode = $state<string | null>(null);
  /** Setup sync: the switch and the last plan (docs/setup-sync.md). */
  setup = $state<SetupStatus | null>(null);
  /** The "Set up from your account" dialog. */
  setupOpen = $state(false);
  #started = false;

  /** Signed in with the beta switch on: the Friends page and "Recommend to a friend" show. */
  get active(): boolean {
    return !!this.status?.enabled && !!this.status?.signedIn;
  }

  get incomingRequests(): number {
    return this.friends.filter((f) => f.status === 'pending' && f.incoming).length;
  }

  get unseen(): number {
    return this.inbox.filter((r) => !r.seen).length;
  }

  get acceptedFriends(): Friend[] {
    return this.friends.filter((f) => f.status === 'accepted');
  }

  start() {
    if (this.#started) return;
    this.#started = true;
    void this.refresh().then(() => {
      void this.refreshSetup();
      if (this.active) void this.refreshSocial();
    });
    void accountApi.onSetupNotice((n) => this.setupNotice(n));
    void accountApi.onChanged(() => {
      const wasActive = this.active;
      void this.refresh().then(() => {
        void this.refreshSetup();
        if (this.active && !wasActive) void this.refreshSocial();
        if (!this.active) {
          this.friends = [];
          this.inbox = [];
          this.feed = [];
        }
      });
    });
    void accountApi.onApprove((code) => (this.approveCode = code));
    void accountApi.onError((message) =>
      ui.toast({ title: "Couldn't sign in", detail: message, tone: 'danger' }),
    );
  }

  async refresh() {
    try {
      this.status = await accountApi.status();
    } catch {
      /* the core isn't up yet; the next event refreshes */
    }
  }

  /** Reads the setup plan and tells the Sources page's "From your account" card. */
  async refreshSetup() {
    try {
      this.setup = this.active ? await accountApi.setupStatus() : null;
    } catch {
      this.setup = null;
    }
    this.publishSetup();
  }

  publishSetup() {
    const r = this.setup?.enabled ? this.setup.result : null;
    if (!r || !this.active) return accountSetup.set(null);
    const total = r.ready.length + r.needsYou.length + r.failed.length;
    accountSetup.set({
      done: r.ready.length,
      total,
      needYou: r.needsYou.length + r.failed.length,
      review: () => (this.setupOpen = true),
    });
  }

  async setSetupEnabled(on: boolean) {
    const st = await this.run(() => accountApi.setupSetEnabled(on), "Couldn't change that");
    if (st) {
      this.setup = st;
      this.publishSetup();
    }
  }

  async retrySetup(key: string | null) {
    const st = await this.run(() => accountApi.setupRetry(key), "Couldn't try again");
    if (st) {
      this.setup = st;
      this.publishSetup();
    }
  }

  /** "Don't set up here" (`skip`) or "Set up here": this computer only. */
  async skipSetup(key: string, skip: boolean) {
    const st = await this.run(
      () => accountApi.setupSkip(key, skip),
      skip ? "Couldn't skip that" : "Couldn't set that up",
    );
    if (st) {
      this.setup = st;
      this.publishSetup();
    }
  }

  /** A sync set something up: one toast, with the dialog behind it. */
  setupNotice(n: SetupNotice) {
    void this.refreshSetup();
    if (n.changed <= 0) return;
    const rest = n.needYou + n.failed;
    ui.toast(
      {
        title: `Set up ${n.ready} of ${n.total} from your account`,
        detail: rest ? `${rest} ${rest === 1 ? 'needs' : 'need'} you.` : undefined,
        icon: 'refresh',
        action: { label: 'View', run: () => (this.setupOpen = true) },
      },
      7000,
    );
  }

  async refreshSocial() {
    if (!this.active) return;
    this.socialLoading = true;
    try {
      const [friends, inbox, feed] = await Promise.all([
        accountApi.friends(),
        accountApi.inbox(),
        accountApi.feed(),
      ]);
      this.friends = friends;
      this.inbox = inbox;
      this.feed = feed;
      this.socialError = null;
    } catch (e) {
      this.socialError = errorText(e);
    } finally {
      this.socialLoading = false;
    }
  }

  async run<T>(work: () => Promise<T>, failure: string): Promise<T | undefined> {
    try {
      return await work();
    } catch (e) {
      ui.toast({ title: failure, detail: errorText(e), tone: 'danger' });
      return undefined;
    }
  }

  img(url: string | null | undefined): string | null {
    return remoteImg(url, isTauri, platform === 'windows');
  }

  /** Opens a shared title: its page when it's here or its source is installed, else a search in the right mode. */
  async open(kind: string, item: SharedItem) {
    const target = await this.run(() => accountApi.openItem(kind, item), "Couldn't open this title");
    if (!target) return;
    if (target.type === 'manga') {
      if (settings.value.mode !== 'manga' && settings.value.enabledModes.manga) settings.set('mode', 'manga');
      return void goto(`/manga/${target.id}`);
    }
    if (target.type === 'media') {
      const mode = target.kind === 'anime' ? 'anime' : 'movies';
      if (settings.value.mode !== mode && settings.value.enabledModes[mode]) settings.set('mode', mode);
      return void goto(`/title/${target.kind}/${target.id}`);
    }
    const mode = target.mode as 'manga' | 'anime' | 'movies';
    if (settings.value.mode !== mode && settings.value.enabledModes[mode]) settings.set('mode', mode);
    void goto(`/search?q=${encodeURIComponent(target.query)}`);
  }
}

export const account = new AccountStore();
