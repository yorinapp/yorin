import { isTauri } from '$lib/platform';

/**
 * Browse's source preferences: pinned sources, sources hidden from Browse, the last one used. A source of any kind
 * (manga, media, novel, server) is keyed by its decimal source ID; an add-on or a row without one by its row key.
 * The decimal ones are mirrored to the core, which carries them in setup sync (`source` rows, `pinned`/`hidden`);
 * the rest stay on this computer. The last used one is a browse-page address and never leaves this computer.
 */
const K = {
  pinned: 'yorin.sources.pinned',
  hidden: 'yorin.sources.hidden',
  last: 'yorin.sources.lastUsed',
  showPinned: 'yorin.sources.showPinned',
  showLast: 'yorin.sources.showLastUsed',
  onlySearchPinned: 'yorin.sources.onlySearchPinned',
};

const read = <T>(key: string, fallback: T): T => {
  try {
    const v = localStorage.getItem(key);
    return v === null ? fallback : (JSON.parse(v) as T);
  } catch {
    return fallback;
  }
};
const write = (key: string, v: unknown) => {
  try {
    localStorage.setItem(key, JSON.stringify(v));
  } catch {
    /* private mode */
  }
};

/** A decimal source ID: what setup sync carries. */
export const isSourceId = (key: string) => /^-?\d+$/.test(key);

/** Pins from before 2026-12-22 were browse-page addresses: `/sources/<id>` and `/sources/novel/<id>` become the ID. */
export function migratePinKey(key: string): string {
  return /^\/sources\/(?:novel\/)?(-?\d+)$/.exec(key)?.[1] ?? key;
}

/** `ids` with the synced (decimal) ones replaced by `theirs`; device-only keys stay where they were. */
export function withSynced(ids: string[], theirs: string[]): string[] {
  const local = ids.filter((k) => !isSourceId(k));
  const kept = ids.filter((k) => isSourceId(k) && theirs.includes(k));
  const added = theirs.filter((k) => !kept.includes(k));
  return [...kept, ...added, ...local];
}

class SourcePrefs {
  /** Pinned sources in pin order: source IDs, add-on keys, or (pinned before 2026-12-22) a browse address. */
  pinned = $state<string[]>([]);
  /** Sources hidden from Browse. */
  hidden = $state<string[]>([]);
  lastUsed = $state<string | null>(null);
  showPinned = $state(true);
  showLast = $state(true);
  /** Settings › Library › Global search: "Only search pinned sources" (off by default). */
  onlySearchPinned = $state(false);
  #loaded = false;

  load() {
    if (this.#loaded || typeof localStorage === 'undefined') return;
    this.#loaded = true;
    this.pinned = [...new Set(read<string[]>(K.pinned, []).map(migratePinKey))];
    this.hidden = read(K.hidden, []);
    this.lastUsed = read(K.last, null);
    this.showPinned = read(K.showPinned, true);
    this.showLast = read(K.showLast, true);
    this.onlySearchPinned = read(K.onlySearchPinned, false);
  }

  isPinned = (key: string | null) => !!key && this.pinned.includes(key);
  isHidden = (key: string | null) => !!key && this.hidden.includes(key);
  /** Every key of a row (an extension can have several sources) is pinned. */
  allPinned = (keys: string[]) => keys.length > 0 && keys.every((k) => this.pinned.includes(k));
  allHidden = (keys: string[]) => keys.length > 0 && keys.every((k) => this.hidden.includes(k));

  toggle(key: string) {
    this.setPinned([key], !this.isPinned(key));
  }

  /** Pins or unpins a row's keys; `also` (its browse address, pinned before IDs) goes with an unpin. */
  setPinned(keys: string[], on: boolean, also: string[] = []) {
    this.load();
    const drop = new Set([...keys, ...also]);
    this.pinned = on
      ? [...this.pinned, ...keys.filter((k) => !this.pinned.includes(k))]
      : this.pinned.filter((k) => !drop.has(k));
    write(K.pinned, this.pinned);
    this.#push();
  }

  setHidden(keys: string[], on: boolean) {
    this.load();
    this.hidden = on
      ? [...this.hidden, ...keys.filter((k) => !this.hidden.includes(k))]
      : this.hidden.filter((k) => !keys.includes(k));
    write(K.hidden, this.hidden);
    this.#push();
  }

  /** Takes the account's pinned and hidden sources from the core, without sending them back. */
  adopt(theirs: { pinned: string[]; hidden: string[] }) {
    this.load();
    this.pinned = withSynced(this.pinned, theirs.pinned);
    this.hidden = withSynced(this.hidden, theirs.hidden);
    write(K.pinned, this.pinned);
    write(K.hidden, this.hidden);
  }

  /** The synced part, as the core keeps it. */
  synced() {
    return { pinned: this.pinned.filter(isSourceId), hidden: this.hidden.filter(isSourceId) };
  }

  #push() {
    if (isTauri)
      void import('$lib/ipc/bindings')
        .then((m) => m.commands.setupSourceChoices(this.synced()))
        .catch(() => {});
  }

  use(key: string) {
    this.load();
    if (this.lastUsed === key) return;
    this.lastUsed = key;
    write(K.last, key);
  }

  setOnlySearchPinned(on: boolean) {
    this.onlySearchPinned = on;
    write(K.onlySearchPinned, on);
  }

  setShow(which: 'pinned' | 'last', on: boolean) {
    if (which === 'pinned') {
      this.showPinned = on;
      write(K.showPinned, on);
    } else {
      this.showLast = on;
      write(K.showLast, on);
    }
  }
}

export const sourcePrefs = new SourcePrefs();

if (isTauri) {
  // The core's lists (the account's, once applied) win; ones chosen here before the core kept them go there once.
  void Promise.all([import('$lib/ipc/bindings'), import('@tauri-apps/api/event')])
    .then(async ([{ commands }, { listen }]) => {
      sourcePrefs.load();
      const theirs = await commands.setupSourceChoices(null);
      const mine = sourcePrefs.synced();
      if (!theirs.pinned.length && !theirs.hidden.length && (mine.pinned.length || mine.hidden.length))
        await commands.setupSourceChoices(mine);
      else sourcePrefs.adopt(theirs);
      await listen<{ pinned: string[]; hidden: string[] }>('setup-source-choices', (e) =>
        sourcePrefs.adopt(e.payload),
      );
    })
    .catch(() => {});
}

/** What Browse lists of `list`: hidden ones left out, pinned ones first (each part in the order given). */
export function forBrowse<T>(list: T[], key: (t: T) => string): T[] {
  sourcePrefs.load();
  const shown = list.filter((t) => !sourcePrefs.isHidden(key(t)));
  return [
    ...shown.filter((t) => sourcePrefs.isPinned(key(t))),
    ...shown.filter((t) => !sourcePrefs.isPinned(key(t))),
  ];
}

/** The sources a global search asks: all of them, or (with the option on) just the pinned ones. */
export function searchableSources<T extends { id: string }>(
  list: T[],
  pinned: string[],
  onlyPinned: boolean,
): T[] {
  if (!onlyPinned) return list;
  const ids = pinned.map((h) => h.replace(/^\/sources\//, ''));
  return list.filter((s) => ids.includes(s.id));
}
