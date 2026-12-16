import type { ImportChoices, ImportSnapshot, StremioImportApi } from './api';

/**
 * The browser stand-in: the same walk-through as the core (code, preview, import, result) with demo numbers and no
 * network. `?mockStremio=link|preview|progress|result|failed` stops at that step, for screenshots; without it the
 * code confirms itself after a few seconds.
 */
const empty = (): ImportSnapshot => ({
  phase: 'idle',
  code: null,
  link: null,
  qrSvg: null,
  done: 0,
  total: 0,
  current: '',
  error: null,
  signInAgain: false,
  preview: {
    email: '',
    movies: 0,
    shows: 0,
    anime: 0,
    inProgress: 0,
    episodesWatched: 0,
    cantPlace: 0,
    libraryCount: 0,
    addons: 0,
  },
  result: {
    added: 0,
    alreadyThere: 0,
    episodesWatched: 0,
    resumePoints: 0,
    addonsAdded: 0,
    addonsSkipped: 0,
    skippedTitles: [],
  },
  account: { connected: false, email: null, lastImportAt: null },
});

const PREVIEW = {
  email: 'you@example.com',
  movies: 128,
  shows: 46,
  anime: 12,
  inProgress: 9,
  episodesWatched: 1204,
  cantPlace: 3,
  libraryCount: 186,
  addons: 7,
};

const RESULT = {
  added: 171,
  alreadyThere: 15,
  episodesWatched: 1204,
  resumePoints: 9,
  addonsAdded: 5,
  addonsSkipped: 2,
  skippedTitles: ['Example Title tt0000001', 'Example Title tt0000002', 'Example Title tt0000003'],
};

/** A made-up QR-looking square (the real one comes from the core): three finder squares and noise. */
function demoQr(): string {
  const n = 25;
  let path = '';
  const finder = (x0: number, y0: number) => {
    for (let y = 0; y < 7; y++)
      for (let x = 0; x < 7; x++) {
        const edge = x === 0 || y === 0 || x === 6 || y === 6;
        const core = x >= 2 && x <= 4 && y >= 2 && y <= 4;
        if (edge || core) path += `M${x0 + x + 2} ${y0 + y + 2}h1v1h-1z`;
      }
  };
  finder(0, 0);
  finder(n - 7, 0);
  finder(0, n - 7);
  let seed = 7;
  for (let y = 0; y < n; y++)
    for (let x = 0; x < n; x++) {
      const inFinder = (x < 8 && y < 8) || (x >= n - 8 && y < 8) || (x < 8 && y >= n - 8);
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      if (!inFinder && seed % 5 < 2) path += `M${x + 2} ${y + 2}h1v1h-1z`;
    }
  const size = n + 4;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size} ${size}" shape-rendering="crispEdges"><rect width="${size}" height="${size}" fill="#fff"/><path d="${path}" fill="#000"/></svg>`;
}

let snap = empty();
const listeners = new Set<(s: ImportSnapshot) => void>();
let timers: ReturnType<typeof setTimeout>[] = [];

const stop = () => {
  timers.forEach(clearTimeout);
  timers = [];
};
const set = (patch: Partial<ImportSnapshot>) => {
  snap = { ...snap, ...patch };
  listeners.forEach((f) => f(snap));
};
const later = (ms: number, f: () => void) => void timers.push(setTimeout(f, ms));
const stopAt = () =>
  typeof location === 'undefined' ? null : new URLSearchParams(location.search).get('mockStremio');

function linking() {
  set({
    ...empty(),
    phase: 'linking',
    code: '4HO4',
    link: 'https://link.stremio.com/?code=4HO4',
    qrSvg: demoQr(),
  });
}

function loading() {
  set({
    ...empty(),
    phase: 'loading',
    account: { ...snap.account, connected: true, email: 'you@example.com' },
  });
  later(700, () => set({ phase: 'preview', preview: PREVIEW }));
}

function importing(total: number) {
  let done = 0;
  set({ phase: 'importing', done: 0, total, current: '' });
  const tick = () => {
    done = Math.min(total, done + 9);
    set({ done, current: `Example Title ${done}` });
    if (done < total) return later(120, tick);
    set({
      phase: 'finished',
      current: '',
      result: RESULT,
      account: { connected: true, email: 'you@example.com', lastImportAt: Date.now() },
    });
  };
  later(120, tick);
}

export const mockStremioImportApi: StremioImportApi = {
  snapshot: async () => snap,
  begin: async () => {
    stop();
    const at = stopAt();
    if (snap.phase === 'importing') return;
    if (at === 'preview')
      return set({
        ...empty(),
        phase: 'preview',
        preview: PREVIEW,
        account: { connected: true, email: 'you@example.com', lastImportAt: null },
      });
    if (at === 'progress')
      return set({
        ...empty(),
        phase: 'importing',
        done: 87,
        total: 186,
        current: 'Example Title 87',
        preview: PREVIEW,
      });
    if (at === 'result')
      return set({
        ...empty(),
        phase: 'finished',
        result: RESULT,
        account: { connected: true, email: 'you@example.com', lastImportAt: Date.now() },
      });
    if (at === 'failed')
      return set({
        ...empty(),
        phase: 'failed',
        error: 'Your Stremio session ended. Sign in again.',
        signInAgain: true,
      });
    if (snap.account.connected) return loading();
    linking();
    if (at !== 'link') later(5000, loading);
  },
  retry: async () => {
    if (snap.signInAgain) snap = { ...snap, account: { connected: false, email: null, lastImportAt: null } };
    snap = { ...snap, signInAgain: false };
    await mockStremioImportApi.begin();
  },
  close: async () => {
    if (snap.phase === 'importing') return;
    stop();
    set({ ...empty(), account: snap.account });
  },
  cancel: async () => {
    stop();
    if (snap.phase === 'importing') return set({ phase: 'finished', result: RESULT });
    set({ ...empty(), account: snap.account });
  },
  disconnect: async () => {
    stop();
    set(empty());
  },
  start: async (_choices: ImportChoices) => importing(snap.preview.libraryCount || 186),
  onChanged: async (fn) => (listeners.add(fn), () => listeners.delete(fn)),
};
