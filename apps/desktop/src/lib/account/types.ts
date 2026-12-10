/** Yorin account (beta): the shapes `src-tauri/src/account.rs` returns (contracts/fixtures/sync/README.md). */

export type Provider = 'google' | 'discord';
/** The closed beta: only approved accounts sync (contract § Closed beta). */
export type BetaStatus = 'approved' | 'waitlist' | 'blocked';
/** What redeeming an invite code answered. */
export type Redeem = 'approved' | 'invalid' | 'expired' | 'used_up' | 'blocked';
export type SharedKind = 'manga' | 'anime' | 'movie' | 'tv';

export interface Profile {
  userId: string;
  displayName: string;
  avatarUrl: string | null;
  /** 8 letters and digits friends type to add you. */
  friendCode: string;
  shareActivity: boolean;
}

export interface CloudSync {
  running: boolean;
  lastSync: number | null;
  lastError: string | null;
  library: number;
  progress: number;
  categories: number;
  lastPushed: number;
  lastPulled: number;
  lastApplied: number;
}

export interface AccountStatus {
  /** This build has an account backend (`YORIN_ACCOUNT_URL` / `YORIN_ACCOUNT_KEY`). */
  available: boolean;
  enabled: boolean;
  signedIn: boolean;
  signingIn: Provider | null;
  userId: string | null;
  email: string | null;
  profile: Profile | null;
  sync: CloudSync;
  deviceId: string;
  /** "Share what I'm playing with my devices" (Continue on), per device; on by default. */
  shareNowPlaying: boolean;
  /** "Show what my other devices are playing" (Continue on), per device; on by default. Off hides the cards and hints. */
  continueOnShow: boolean;
  /** `waitlist` / `blocked` once a sync was refused, `approved` after one went through, null before. */
  beta: BetaStatus | null;
}

export interface Device {
  id: string;
  name: string;
  platform: string;
  appVersion: string;
  lastSeen: number;
}

export interface QrLogin {
  svg: string;
  link: string;
  pairCode: string;
  expiresAt: number;
}

export interface Approved {
  deviceName: string;
  platform: string;
  pairCode: string;
}

export interface Friend {
  userId: string;
  displayName: string;
  avatarUrl: string | null;
  status: 'pending' | 'accepted' | string;
  incoming: boolean;
  createdAt: number;
}

export type FriendRequest = 'requested' | 'accepted' | 'not_found' | 'self';

/** A title as recommendations and the feed carry it (snake_case: it is the server's JSON). */
export interface SharedItem {
  title: string;
  cover: string | null;
  item_key: string;
  external_ids: Partial<Record<string, string>>;
  source_id: string;
  url: string;
}

export interface Recommendation {
  id: string;
  sender: string;
  recipient: string;
  kind: SharedKind | string;
  item: SharedItem;
  note: string;
  seen: boolean;
  createdAt: number;
}

export interface Activity {
  id: string;
  userId: string;
  kind: 'added' | 'finished' | 'started' | 'rated' | string;
  item: SharedItem;
  itemKind: SharedKind | string | null;
  createdAt: number;
}

export type TitleOwner = 'manga' | 'media';

export type OpenTarget =
  | { type: 'manga'; id: number }
  | { type: 'media'; kind: string; id: number }
  | { type: 'search'; query: string; mode: string };

/** A line of the setup dialog (`yorin_account::setup_sync::SetupEntry`). `reason` is the contract's: `secret`,
 *  `sign_in`, `platform`, `unknown`, `invalid`, or `error` with the `message`. */
export interface SetupEntry {
  key: string;
  name: string;
  reason: string | null;
  message: string | null;
  /** For a repository that failed or can't be used here: how many items wait on it (not listed one by one). */
  dependents?: number;
}

/** The last setup plan. */
export interface SetupResult {
  at: number;
  ready: SetupEntry[];
  needsYou: SetupEntry[];
  failed: SetupEntry[];
  unavailable: SetupEntry[];
  /** Rows skipped on this computer ("Don't set up here"): out of the groups and the counts. */
  skipped: SetupEntry[];
  /** Items the last sync installed, updated or removed. */
  changed: number;
}

/** Settings › Account › Sync sources and extensions, and the last plan. */
export interface SetupStatus {
  enabled: boolean;
  running: boolean;
  result: SetupResult | null;
}

/** After a sync that set something up: the toast's numbers. */
export interface SetupNotice {
  changed: number;
  total: number;
  ready: number;
  needYou: number;
  failed: number;
}
