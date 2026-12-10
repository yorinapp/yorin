import { listen } from '@tauri-apps/api/event';
import { commands, type ContinueCard, type ContinueHint, type ContinueOnTarget } from '$lib/ipc/bindings';
import { isTauri } from '$lib/platform';

/** Continue on: the cards of the account's other devices. The core over IPC in the app, sample cards in the browser. */
export interface ContinueOnApi {
  cards(): Promise<ContinueCard[]>;
  /** Hides that device's record until it publishes a newer one. */
  dismiss(card: ContinueCard): Promise<void>;
  /** `resume` writes the position here and says where to go; without it only the title page. */
  open(card: ContinueCard, resume: boolean): Promise<ContinueOnTarget>;
  /** The title page hint from a now-playing record (`kind` is `manga` or `media`). */
  hint(kind: 'manga' | 'media', id: number): Promise<ContinueHint | null>;
  onChanged(listener: () => void): Promise<() => void>;
}

const tauriApi: ContinueOnApi = {
  cards: () => commands.continueOnCards(),
  dismiss: async (c) => void (await commands.continueOnDismiss(c.deviceId, c.at)),
  open: (c, resume) => commands.continueOnOpen(c.deviceId, resume),
  hint: (kind, id) => commands.continueOnHint(kind, id),
  onChanged: (fn) => listen('continue-on-changed', () => fn()),
};

const MIN = 60_000;
const now = Date.now();
let sample: ContinueCard[] = [
  {
    deviceId: 'iphone',
    deviceName: 'iPhone',
    at: now - 20_000,
    kind: 'media',
    playing: true,
    title: 'Frieren: Beyond Journey’s End',
    cover: null,
    unitLabel: 'S1 E4',
    position: 23 * MIN + 41_000,
    length: 24 * MIN + 10_000,
    sourceName: 'Cinemeta',
    providerName: 'Cinemeta',
    now,
  },
  {
    deviceId: 'ipad',
    deviceName: 'iPad',
    at: now - 120 * MIN,
    kind: 'manga',
    playing: false,
    title: 'Dungeon Meshi',
    cover: null,
    unitLabel: 'Ch. 42',
    position: 13,
    length: 31,
    sourceName: 'MangaSource EN',
    providerName: null,
    now,
  },
  {
    deviceId: 'tv',
    deviceName: 'Living room TV',
    at: now - 30 * 60 * MIN,
    kind: 'media',
    playing: false,
    title: 'Dune: Part Two',
    cover: null,
    unitLabel: 'Movie',
    position: 72 * MIN + 5_000,
    length: 166 * MIN,
    sourceName: 'Cinemeta',
    providerName: 'Cinemeta',
    now,
  },
];
const listeners = new Set<() => void>();

const mockApi: ContinueOnApi = {
  cards: async () => sample.map((c) => ({ ...c, now: Date.now() })),
  dismiss: async (c) => {
    sample = sample.filter((x) => x.deviceId !== c.deviceId);
    listeners.forEach((l) => l());
  },
  open: async (c) =>
    c.kind === 'manga'
      ? {
          kind: 'missingSource',
          sourceId: '1',
          sourceName: c.sourceName ?? 'this source',
          title: c.title,
          deviceName: c.deviceName,
          unitLabel: c.unitLabel,
          position: c.position,
          novel: false,
        }
      : { kind: 'search', query: c.title, scope: 'anime' },
  hint: async () => null,
  onChanged: async (fn) => {
    listeners.add(fn);
    return () => void listeners.delete(fn);
  },
};

export const continueOnApi: ContinueOnApi = isTauri ? tauriApi : mockApi;
