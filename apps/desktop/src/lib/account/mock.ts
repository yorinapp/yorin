import type { AccountApi } from './api';
import type {
  AccountStatus,
  Activity,
  Device,
  Friend,
  Profile,
  QrLogin,
  Recommendation,
  SetupEntry,
  SetupNotice,
  SetupResult,
  SetupStatus,
} from './types';

/** The browser mock: sign-in succeeds at once, friends and the feed are a small fixed cast, nothing leaves memory. */
const listeners = new Set<() => void>();
const emit = () => listeners.forEach((fn) => fn());
const now = () => Date.now();
const min = 60_000;

let enabled = false;
let profile: Profile | null = null;
let lastSync: number | null = null;
/** The browser mock starts on the waitlist; the invite code YORIN2026 lets it in. */
let beta: 'approved' | 'waitlist' = 'waitlist';
let devices: Device[] = [];
let friends: Friend[] = [
  {
    userId: 'u-mika',
    displayName: 'Mika',
    avatarUrl: null,
    status: 'accepted',
    incoming: false,
    createdAt: now() - 9e8,
  },
  {
    userId: 'u-ren',
    displayName: 'Ren',
    avatarUrl: null,
    status: 'pending',
    incoming: true,
    createdAt: now() - 3e6,
  },
];
let inbox: Recommendation[] = [
  {
    id: 'r1',
    sender: 'u-mika',
    recipient: 'me',
    kind: 'anime',
    note: 'The best thing I watched this year. Start with the first episode, trust me.',
    seen: false,
    createdAt: now() - 40 * min,
    item: {
      title: 'Frieren: Beyond Journey’s End',
      cover: null,
      item_key: 'media:1:/frieren',
      external_ids: { anilist: '154587' },
      source_id: '1',
      url: '/frieren',
    },
  },
  {
    id: 'r2',
    sender: 'u-mika',
    recipient: 'me',
    kind: 'movie',
    note: '',
    seen: true,
    createdAt: now() - 3 * 24 * 60 * min,
    item: { title: 'Sintel', cover: null, item_key: '', external_ids: {}, source_id: '', url: '' },
  },
];
const feed: Activity[] = [
  {
    id: 'a1',
    userId: 'u-mika',
    kind: 'finished',
    itemKind: 'manga',
    createdAt: now() - 2 * 60 * min,
    item: { title: 'Berserk', cover: null, item_key: '', external_ids: {}, source_id: '', url: '' },
  },
  {
    id: 'a2',
    userId: 'u-mika',
    kind: 'added',
    itemKind: 'tv',
    createdAt: now() - 26 * 60 * min,
    item: { title: 'Severance', cover: null, item_key: '', external_ids: {}, source_id: '', url: '' },
  },
];

let sharing = true;
let showing = true;

/** Setup sync, as the board shows it: 14 of 17 ready, what needs you, what failed, what this computer can't run. */
let setupOn = true;
let setupNotices = true;
const entry = (
  key: string,
  name: string,
  reason: string | null = null,
  message: string | null = null,
): SetupEntry => ({
  key,
  name,
  reason,
  message,
});
const setupResult: SetupResult = {
  at: Date.now() - 2 * 60_000,
  needsYou: [
    entry('addon:stremio:stremio-secret://streams.example.org/0123456789abcdef', 'Private Streams', 'secret'),
    entry('server:jellyfin:https://media.example.org|ana', 'Home Jellyfin', 'sign_in'),
  ],
  failed: [
    entry('ext:yorin-js:en.examplescans', 'Example Scans', 'error', 'Download didn’t match its checksum'),
  ],
  unavailable: [
    ...['Example', 'Moonleaf', 'Nightfall', 'Kurofune', 'Amber Archive', 'Paper Lantern'].map((n) =>
      entry(
        `ext:mihon-apk:eu.kanade.tachiyomi.extension.en.${n.toLowerCase().replace(/ /g, '')}`,
        n,
        'platform',
      ),
    ),
    entry('server:suwayomi:http://192.168.1.20:4567|', 'Suwayomi at home', 'unknown'),
  ],
  skipped: [],
  ready: [
    ...['Example JS', 'Example list', 'Example media'].map((n) => entry(`repo:yorin-js:https://${n}`, n)),
    ...[
      'Comix Reader',
      'Mangapill',
      'Toonily',
      'Aidoku Demo',
      'Nyaa',
      'Anime Hub',
      'Zangetsu Mix',
      'Cinema',
    ].map((n) => entry(`ext:yorin-js:${n}`, n)),
    entry('plugin:lnreader:example.novels', 'Example Novels'),
    entry('plugin:lnreader:royal.road', 'Royal Road'),
    entry('addon:stremio:https://addon.example.org/manifest.json', 'Cinemeta mirror'),
  ],
  changed: 0,
};
const skippedFrom = new Map<string, 'needsYou' | 'failed' | 'unavailable'>();
const setupListeners = new Set<(n: SetupNotice) => void>();
function setupStatus(): SetupStatus {
  const live = profile != null && beta === 'approved';
  return { enabled: setupOn, running: false, result: live && setupOn ? setupResult : null };
}

function status(): AccountStatus {
  return {
    available: true,
    enabled,
    signedIn: profile != null,
    signingIn: null,
    userId: profile?.userId ?? null,
    email: profile ? 'you@example.com' : null,
    profile,
    sync: {
      running: false,
      lastSync,
      lastError: null,
      library: profile ? 42 : 0,
      progress: profile ? 615 : 0,
      categories: profile ? 4 : 0,
      lastPushed: profile ? 3 : 0,
      lastPulled: profile ? 5 : 0,
      lastApplied: profile ? 2 : 0,
    },
    deviceId: 'MOCK-DEVICE',
    shareNowPlaying: sharing,
    continueOnShow: showing,
    beta: profile ? beta : null,
  };
}

function signInNow() {
  profile = {
    userId: 'me',
    displayName: 'You',
    avatarUrl:
      "data:image/svg+xml;utf8,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64'%3E%3Cdefs%3E%3ClinearGradient id='g' x1='0' y1='0' x2='1' y2='1'%3E%3Cstop offset='0' stop-color='%23f4a261'/%3E%3Cstop offset='1' stop-color='%23e76f51'/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect width='64' height='64' fill='url(%23g)'/%3E%3Ccircle cx='32' cy='25' r='11' fill='%23fff3e0'/%3E%3Cpath d='M10 64c2-16 12-23 22-23s20 7 22 23z' fill='%23264653'/%3E%3C/svg%3E",
    friendCode: 'K7MQ2XRA',
    shareActivity: false,
  };
  if (beta === 'approved') lastSync = now();
  devices = [
    { id: 'mock-device', name: 'This computer', platform: 'desktop', appVersion: '0.1.5', lastSeen: now() },
    { id: 'phone', name: 'iPhone', platform: 'ios', appVersion: '1.60', lastSeen: now() - 50 * min },
  ];
  emit();
}

const delay = <T>(v: T, ms = 250) => new Promise<T>((r) => setTimeout(() => r(v), ms));

export const mockAccountApi: AccountApi = {
  status: async () => status(),
  setEnabled: async (on) => {
    enabled = on;
    emit();
    return status();
  },
  setShareNowPlaying: async (on) => {
    sharing = on;
    emit();
  },
  setContinueOnShow: async (on) => {
    showing = on;
    emit();
  },
  signIn: async () => void setTimeout(signInNow, 600),
  completeLink: async () => signInNow(),
  cancelSignIn: async () => {},
  qrStart: async (): Promise<QrLogin> => {
    setTimeout(signInNow, 8000);
    const cells = Array.from({ length: 21 * 21 }, (_, i) => ((i * 7919) % 5 < 2 ? 1 : 0));
    const path = cells
      .map((c, i) => (c ? `M${(i % 21) + 2} ${Math.floor(i / 21) + 2}h1v1h-1z` : ''))
      .join('');
    return {
      svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 25 25"><rect width="25" height="25" fill="#fff"/><path d="${path}" fill="#000"/></svg>`,
      link: 'yorin://login?code=mock',
      pairCode: '0420',
      expiresAt: now() + 5 * min,
    };
  },
  approve: async () => delay({ deviceName: 'Living room TV', platform: 'tv', pairCode: '0420' }),
  signOut: async () => {
    profile = null;
    lastSync = null;
    emit();
    return status();
  },
  deleteAccount: async () => {
    profile = null;
    emit();
    return status();
  },
  exportTo: async () => {},
  updateProfile: async (name, share) => {
    if (profile)
      profile = {
        ...profile,
        displayName: name ?? profile.displayName,
        shareActivity: share ?? profile.shareActivity,
      };
    emit();
    return status();
  },
  devices: async () => devices,
  removeDevice: async (id) => (devices = devices.filter((d) => d.id !== id)),
  syncNow: async () => {
    if (beta === 'approved') lastSync = now();
    const st = await delay(status(), 700);
    if (beta === 'approved' && setupOn && setupNotices) {
      setupNotices = false;
      setupResult.changed = 3;
      const n = { changed: 3, total: 17, ready: 14, needYou: 2, failed: 1 };
      setupListeners.forEach((fn) => fn(n));
    }
    return st;
  },
  setupStatus: async () => setupStatus(),
  setupSetEnabled: async (on) => {
    setupOn = on;
    emit();
    return setupStatus();
  },
  setupRetry: async () => setupStatus(),
  setupSkip: async (key, skip) => {
    const groups = ['needsYou', 'failed', 'unavailable'] as const;
    if (skip) {
      for (const g of groups) {
        const e = setupResult[g].find((x) => x.key === key);
        if (!e) continue;
        setupResult[g] = setupResult[g].filter((x) => x !== e);
        setupResult.skipped.push(e);
        skippedFrom.set(key, g);
      }
    } else {
      const e = setupResult.skipped.find((x) => x.key === key);
      if (e) {
        setupResult.skipped = setupResult.skipped.filter((x) => x !== e);
        setupResult[skippedFrom.get(key) ?? 'failed'].push(e);
      }
    }
    return setupStatus();
  },
  onSetupNotice: async (fn) => {
    setupListeners.add(fn);
    return () => setupListeners.delete(fn);
  },
  redeemInvite: async (code) => {
    if (code.replace(/\W/g, '').toUpperCase() !== 'YORIN2026') return delay('invalid' as const);
    beta = 'approved';
    lastSync = now();
    emit();
    return delay('approved' as const);
  },

  friends: async () => friends,
  requestFriend: async (code) =>
    code.replace(/\W/g, '').toUpperCase() === 'K7MQ2XRA' ? 'self' : 'requested',
  acceptFriend: async (id) =>
    (friends = friends.map((f) => (f.userId === id ? { ...f, status: 'accepted', incoming: false } : f))),
  removeFriend: async (id) => (friends = friends.filter((f) => f.userId !== id)),
  inbox: async () => inbox,
  markSeen: async (id) => void (inbox = inbox.map((r) => (r.id === id ? { ...r, seen: true } : r))),
  feed: async () => feed,
  recommend: async (to) => delay(to.length),
  openItem: async (kind, item) => ({
    type: 'search',
    query: item.title,
    mode: kind === 'manga' ? 'manga' : kind === 'anime' ? 'anime' : 'movies',
  }),

  onChanged: async (fn) => {
    listeners.add(fn);
    return () => listeners.delete(fn);
  },
  onApprove: async () => () => {},
  onQrExpired: async () => () => {},
  onError: async () => () => {},
};
