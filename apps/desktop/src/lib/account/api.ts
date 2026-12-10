import type {
  AccountStatus,
  Activity,
  Approved,
  Device,
  Friend,
  FriendRequest,
  OpenTarget,
  Provider,
  QrLogin,
  Redeem,
  Recommendation,
  SetupNotice,
  SetupStatus,
  SharedItem,
  TitleOwner,
} from './types';

/** Yorin account (beta): sign-in, sync, friends. Tauri commands in the app, an in-memory mock in the browser. */
export interface AccountApi {
  status(): Promise<AccountStatus>;
  setEnabled(enabled: boolean): Promise<AccountStatus>;
  /** Continue on: share what this device plays or reads with the account's other devices. Off clears it. */
  setShareNowPlaying(enabled: boolean): Promise<void>;
  /** Continue on: show the other devices' cards and hints here. Off also stops the subscription and polling. */
  setContinueOnShow(enabled: boolean): Promise<void>;
  /** Opens the provider's page in the browser; `onChanged` fires when the app is signed in. */
  signIn(provider: Provider): Promise<void>;
  /** The sign-in address pasted by hand. */
  completeLink(link: string): Promise<void>;
  cancelSignIn(): Promise<void>;
  qrStart(): Promise<QrLogin>;
  approve(code: string): Promise<Approved>;
  signOut(): Promise<AccountStatus>;
  deleteAccount(confirm: string): Promise<AccountStatus>;
  /** Saves the account's data (JSON) to `path`. */
  exportTo(path: string): Promise<void>;
  updateProfile(displayName: string | null, shareActivity: boolean | null): Promise<AccountStatus>;
  devices(): Promise<Device[]>;
  removeDevice(id: string): Promise<Device[]>;
  syncNow(): Promise<AccountStatus>;
  /** Redeems a closed-beta invite code; on `approved` the app syncs at once. */
  redeemInvite(code: string): Promise<Redeem>;

  friends(): Promise<Friend[]>;
  requestFriend(code: string): Promise<FriendRequest>;
  acceptFriend(userId: string): Promise<Friend[]>;
  removeFriend(userId: string): Promise<Friend[]>;
  inbox(): Promise<Recommendation[]>;
  markSeen(id: string): Promise<void>;
  feed(): Promise<Activity[]>;
  recommend(friends: string[], owner: TitleOwner, id: number, note: string): Promise<number>;
  openItem(kind: string, item: SharedItem): Promise<OpenTarget>;

  /** Setup sync (docs/setup-sync.md): the switch and the last plan. */
  setupStatus(): Promise<SetupStatus>;
  setupSetEnabled(enabled: boolean): Promise<SetupStatus>;
  /** Works through failed rows again: one key, or all. */
  setupRetry(key: string | null): Promise<SetupStatus>;
  /** "Don't set up here" (skip) or "Set up here", on this computer only. */
  setupSkip(key: string, skip: boolean): Promise<SetupStatus>;
  /** A sync set something up. */
  onSetupNotice(listener: (notice: SetupNotice) => void): Promise<() => void>;

  onChanged(listener: () => void): Promise<() => void>;
  /** A `yorin://login?code=` link arrived (another device wants to sign in). */
  onApprove(listener: (code: string) => void): Promise<() => void>;
  onQrExpired(listener: () => void): Promise<() => void>;
  onError(listener: (message: string) => void): Promise<() => void>;
}
