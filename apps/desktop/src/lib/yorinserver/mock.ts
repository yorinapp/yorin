import type { EngineView, HostPatch, ServerRepo, ServerView, YorinServerApi } from './types';

/**
 * The browser mock: a small state machine standing in for the server (nothing runs, nothing is downloaded). Open
 * `?yorinServer=running|shared|failed|downloading` to start in a state; "failed" is "port 4610 is in use" until the
 * port is changed. The QR code is a sample drawing, not a real code.
 */
const MB = 1_048_576;

const LOG_FAILED = [
  '18:42:07  Starting Yorin server 1.0.0 (Java 21, macOS arm64)',
  '18:42:07  CloudStream engine: 6 extensions loaded',
  '18:42:08  Suwayomi-Server 2.4 ready on 127.0.0.1 (private port)',
  '18:42:08  Listening on 0.0.0.0:4610 …',
  '18:42:08  Error: address already in use (port 4610)',
  '18:42:08  Stopped. Library and settings are unchanged.',
];

/** A sample QR drawing: three finder squares and a fixed pattern. */
function sampleQr(): string {
  const n = 29;
  let path = '';
  const finder = (x: number, y: number) => {
    for (let i = 0; i < 7; i++)
      for (let j = 0; j < 7; j++) {
        const edge = i === 0 || j === 0 || i === 6 || j === 6;
        const core = i >= 2 && i <= 4 && j >= 2 && j <= 4;
        if (edge || core) path += `M${x + i + 2} ${y + j + 2}h1v1h-1z`;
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

type State = Omit<ServerView, 'engines' | 'pairing' | 'localAddress'>;

/** The scenario named in the address (`?yorinServer=…`), `off` by default. */
export const scenarioFromUrl = () =>
  (typeof location === 'undefined' ? null : new URLSearchParams(location.search).get('yorinServer')) ?? 'off';

const ext = (
  id: string,
  name: string,
  version: string,
  over: Partial<ServerRepo['extensions'][number]> = {},
) => ({
  id,
  name,
  version,
  installed: false,
  hasUpdate: false,
  language: 'en',
  iconUrl: null,
  description: null,
  kinds: ['Movie'],
  down: false,
  error: null,
  hasSettings: false,
  ...over,
});

/** More installed CloudStream extensions for the browser's running server (screens with several rows). */
const demoExtensions = [
  ext('ExampleShows', 'Example Shows', '9', {
    installed: true,
    kinds: ['TvSeries'],
    useForOtherTitles: true,
  }),
  ext('ExampleAnime', 'Example Anime', '21', {
    installed: true,
    kinds: ['Anime'],
    language: 'en',
    useForOtherTitles: false,
  }),
];

/** Made-up repositories (example.org): the page's states in the browser. */
export function sampleRepos(demo = false): ServerRepo[] {
  return [
    {
      family: 'cloudstream',
      url: 'https://cs.example.org/repo.json',
      name: 'Example CloudStream repository',
      description: 'Made-up extensions for the mock',
      extensions: [
        ext('ExampleProvider', 'Example Provider', '3', {
          installed: true,
          hasUpdate: true,
          kinds: ['Movie', 'TvSeries'],
          useForOtherTitles: true,
        }),
        ...(demo ? demoExtensions : []),
        ext('OtherProvider', 'Other Provider', '1', { kinds: ['Anime'] }),
        ext('GoneProvider', 'Gone Provider', '2', { down: true }),
      ],
    },
    {
      family: 'mihon',
      url: 'https://manga.example.org/index.pb',
      name: 'Example manga repository',
      description: null,
      extensions: [
        ext('eu.example.extension.en.one', 'Example Manga', '1.4.5', {
          installed: true,
          hasUpdate: true,
          kinds: [],
        }),
        ext('eu.example.extension.en.two', 'Example Reader', '1.4.1', { kinds: [] }),
        ext('eu.example.extension.en.old', 'Example Old', '1.2.1', {
          kinds: [],
          error: 'Built for extension library 1.2; this server runs 1.4 and 1.6',
        }),
      ],
    },
    {
      family: 'aniyomi',
      url: 'https://anime.example.org/index.min.json',
      name: 'Example anime store',
      description: null,
      extensions: [
        ext('eu.example.animeextension.one', 'Aniyomi: One', '14.5', { installed: true, kinds: [] }),
      ],
    },
  ];
}

export function createMockYorinServerApi(scenario: string): YorinServerApi {
  const listeners = new Set<(v: ServerView) => void>();
  const emit = () => listeners.forEach((fn) => fn(snapshot()));

  let state: State = {
    prefs: {
      enabled: scenario !== 'off',
      port: 4610,
      access: scenario === 'shared' ? 'network' : 'local',
      mihon: false,
      cloudstream: true,
    },
    phase:
      scenario === 'off'
        ? 'off'
        : scenario === 'failed'
          ? 'failed'
          : scenario === 'downloading'
            ? 'downloading'
            : 'running',
    reason:
      scenario === 'failed' ? 'Port 4610 is used by another app. Pick another port or close that app.' : null,
    fail: scenario === 'failed' ? 'portInUse' : null,
    downloaded: scenario === 'downloading' ? 96 * MB : 0,
    total: scenario === 'downloading' ? 210 * MB : null,
    restarts: 0,
    version: scenario === 'off' ? null : '1.0.0',
    installed: scenario !== 'off' && scenario !== 'downloading',
    downloadBytes: 27 * MB,
    suwayomiBytes: 183 * MB,
    log:
      scenario === 'failed'
        ? LOG_FAILED
        : ['Yorin Server 1.0.0 listening on http://127.0.0.1:4610/ (ready in 1412 ms)'],
  };
  let timers: ReturnType<typeof setTimeout>[] = [];

  function engines(): EngineView[] {
    const p = state.prefs;
    const word = (on: boolean): EngineView['status'] =>
      !on
        ? 'off'
        : state.phase === 'running'
          ? 'running'
          : state.phase === 'failed'
            ? 'stopped'
            : state.phase === 'off'
              ? 'off'
              : 'starting';
    return [
      {
        id: 'mihon',
        name: 'Suwayomi',
        detail:
          word(p.mihon) === 'running' || word(p.mihon) === 'stopped'
            ? 'Through Suwayomi · 14 sources'
            : 'Optional: manga through Suwayomi-Server too (Mihon extensions run without it)',
        status: word(p.mihon),
        enabled: p.mihon,
      },
      {
        id: 'cloudstream',
        name: 'CloudStream extensions',
        detail:
          word(p.cloudstream) === 'running' || word(p.cloudstream) === 'stopped'
            ? '6 extensions'
            : 'Movies, shows and anime',
        status: word(p.cloudstream),
        enabled: p.cloudstream,
      },
    ];
  }

  function snapshot(): ServerView {
    return {
      ...state,
      prefs: { ...state.prefs },
      log: [...state.log],
      engines: engines(),
      localAddress: `http://127.0.0.1:${state.prefs.port}`,
      pairing:
        state.phase === 'running' && state.prefs.access === 'network'
          ? { address: `http://192.168.1.20:${state.prefs.port}`, accessKey: '7Q4M-K2XP', qrSvg: sampleQr() }
          : null,
    };
  }

  function set(patch: Partial<State>) {
    state = { ...state, ...patch };
    emit();
  }

  function later(ms: number, fn: () => void) {
    timers.push(setTimeout(fn, ms));
  }

  function stopTimers() {
    timers.forEach(clearTimeout);
    timers = [];
  }

  function begin() {
    stopTimers();
    if (state.prefs.port === 4610 && scenario === 'failed') {
      set({
        phase: 'failed',
        fail: 'portInUse',
        reason: 'Port 4610 is used by another app. Pick another port or close that app.',
        log: LOG_FAILED,
      });
      return;
    }
    const total = 210 * MB;
    const finish = () => {
      set({
        phase: 'starting',
        downloaded: 0,
        total: null,
        installed: true,
        version: '1.0.0',
        reason: null,
        fail: null,
      });
      later(900, () =>
        set({
          phase: 'running',
          log: [
            `Yorin Server 1.0.0 listening on http://${state.prefs.access === 'network' ? '0.0.0.0' : '127.0.0.1'}:${state.prefs.port}/ (ready in 1412 ms)`,
          ],
        }),
      );
    };
    if (state.installed) {
      set({ phase: 'starting', reason: null, fail: null });
      later(700, finish);
      return;
    }
    set({ phase: 'downloading', downloaded: 0, total, reason: null, fail: null });
    for (let i = 1; i <= 8; i++)
      later(i * 300, () => (i === 8 ? finish() : set({ downloaded: (total / 8) * i })));
  }

  if (scenario === 'downloading') {
    later(500, () => set({ downloaded: 150 * MB }));
  }

  let repos = scenario === 'off' ? [] : sampleRepos(scenario === 'shared');
  const find = (family: string, url: string) => {
    const r = repos.find((x) => x.family === family && x.url === url);
    if (!r) throw new Error('The server does not have that repository any more.');
    return r;
  };
  const clone = (r: ServerRepo): ServerRepo => ({ ...r, extensions: r.extensions.map((e) => ({ ...e })) });

  return {
    async repos() {
      return repos.map(clone);
    },
    async repo(family, url) {
      return clone(find(family, url));
    },
    async addRepo(family, url) {
      const have = repos.find((r) => r.family === family && r.url === url);
      if (have) return clone(have);
      const r: ServerRepo = { family, url, name: new URL(url).hostname, description: null, extensions: [] };
      repos = [...repos, r];
      return clone(r);
    },
    async removeRepo(family, url) {
      repos = repos.filter((r) => !(r.family === family && r.url === url));
    },
    async extension(action, family, repoUrl, id) {
      const e = find(family, repoUrl).extensions.find((x) => x.id === id);
      if (!e) throw new Error('That extension is not in the repository any more.');
      e.installed = action !== 'remove';
      e.hasUpdate = false;
    },
    async setOtherTitles(names, on) {
      for (const r of repos)
        for (const e of r.extensions)
          if (r.family === 'cloudstream' && e.installed && names.includes(e.id)) e.useForOtherTitles = on;
    },
    async repoSummary() {
      return {
        repositories: repos.length,
        extensions: repos.flatMap((r) => r.extensions).filter((e) => e.installed).length,
      };
    },
    status: async () => snapshot(),
    async setEnabled(on) {
      state = { ...state, prefs: { ...state.prefs, enabled: on } };
      if (on) begin();
      else {
        stopTimers();
        set({ phase: 'off', reason: null, fail: null });
      }
      return snapshot();
    },
    async configure(patch: HostPatch) {
      const p = { ...state.prefs, ...Object.fromEntries(Object.entries(patch).filter(([, v]) => v != null)) };
      if (p.port < 1024) throw new Error('Pick a port from 1024 to 65535');
      const restart =
        p.enabled &&
        (p.port !== state.prefs.port ||
          p.access !== state.prefs.access ||
          p.mihon !== state.prefs.mihon ||
          p.cloudstream !== state.prefs.cloudstream);
      state = { ...state, prefs: p };
      if (restart) begin();
      else emit();
      return snapshot();
    },
    async retry() {
      begin();
      return snapshot();
    },
    async resetToken() {
      set({ log: [...state.log, 'New access key made. Devices paired before need to connect again.'] });
      return snapshot();
    },
    async log(lines) {
      return state.log.slice(-lines);
    },
    async onChange(fn) {
      listeners.add(fn);
      return () => void listeners.delete(fn);
    },
  };
}

export const mockYorinServerApi = createMockYorinServerApi(scenarioFromUrl());
