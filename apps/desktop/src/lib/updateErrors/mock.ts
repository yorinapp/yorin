import { api } from '$lib/api';
import { mediaApi } from '$lib/media';
import type { UpdateError, UpdateErrors, UpdateErrorsApi, UpdateReason, UpdateScope } from './types';

const MIN = 60_000;
const listeners = new Set<(scope: UpdateScope) => void>();
const notify = (scope: UpdateScope) => listeners.forEach((l) => l(scope));
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

const state: Record<UpdateScope, UpdateErrors> = {
  manga: { finishedAt: null, items: [] },
  anime: { finishedAt: null, items: [] },
  movies: { finishedAt: null, items: [] },
  novels: { finishedAt: null, items: [] },
};
let seeded = false;

const reasons: [UpdateReason, string][] = [
  ['noResponse', 'The source took too long to answer'],
  ['notFound', 'Title not found'],
  ['noResponse', 'The source took too long to answer'],
  ['network', 'Could not reach the server'],
  ['network', 'Could not reach the server'],
  ['sourceMissing', 'Source is not installed'],
];

/** Demo content: the first library titles failed in the last update, ten minutes ago. */
async function seed() {
  if (seeded) return;
  seeded = true;
  const lib = await api.library().catch(() => []);
  state.manga = {
    finishedAt: Date.now() - 10 * MIN,
    items: lib.slice(0, reasons.length).map((e, i): UpdateError => ({
      library: 'manga',
      id: e.id,
      title: e.title,
      coverUrl: e.thumbnailUrl,
      sourceName: e.sourceName,
      reason: reasons[i]![0],
      message: reasons[i]![1],
      at: Date.now() - (10 - i) * MIN,
    })),
  };
}

export const mockUpdateErrorsApi: UpdateErrorsApi = {
  async list(scope) {
    await seed();
    await wait(40);
    return structuredClone(state[scope]);
  },
  async begin(scope) {
    await seed();
    state[scope] = { finishedAt: null, items: [] };
  },
  async finish(scope) {
    state[scope].finishedAt = Date.now();
    notify(scope);
  },
  async updateMedia(_scope, id) {
    await mediaApi.refresh(id);
    return 0;
  },
  async retry(scope, targets) {
    await seed();
    await wait(500);
    // A title its source lost fails again; the others work this time.
    state[scope].items = state[scope].items.filter(
      (e) =>
        !targets.some((t) => t.library === e.library && t.id === e.id) ||
        e.reason === 'notFound' ||
        e.reason === 'sourceMissing',
    );
    notify(scope);
    return structuredClone(state[scope]);
  },
  async onChanged(fn) {
    listeners.add(fn);
    return () => void listeners.delete(fn);
  },
};
