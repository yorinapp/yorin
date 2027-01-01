/** Tracking and Discover shapes (the Rust side is `src-tauri/src/tracking`). */

export type TrackerId =
  | 'anilist'
  | 'myanimelist'
  | 'kitsu'
  | 'mangaupdates'
  | 'trakt'
  | 'simkl'
  | 'hardcover'
  | 'novelupdates'
  | 'novellist';
export type TrackKind = 'manga' | 'anime' | 'tv' | 'movie' | 'novel';
/** `token`: a personal API token pasted in the app (Hardcover). `web`: the site's own login page in a window (Novel Updates, NovelList). */
export type LoginKind = 'browser' | 'password' | 'pin' | 'token' | 'web';

/** A cached English title of a library series (`title_alias`), keyed by the normalised title and kind. */
export interface TitleAlias {
  titleKey: string;
  kind: string;
  english: string;
}
/** `manga` → manga_sync (manga ids), `media` → media_track (anime / TV / movie ids), `novel` → novel_track. */
export type Owner = 'manga' | 'media' | 'novel';

export interface TrackerInfo {
  tracker: TrackerId;
  name: string;
  short: string;
  color: string;
  loginKind: LoginKind;
  kinds: TrackKind[];
  loggedIn: boolean;
  username: string | null;
  configured: boolean;
  redirect: string;
  setupHint: string | null;
}

export interface TrackEntry {
  trackerId: number;
  remoteId: number;
  libraryId: number | null;
  title: string;
  progress: number;
  total: number;
  status: number;
  score: number;
  remoteUrl: string;
  startDate: number;
  finishDate: number;
  private: boolean;
  remoteUpdatedAt: number;
}

export interface Choice {
  value: number;
  label: string;
}

export interface TrackLink {
  tracker: TrackerId;
  entry: TrackEntry;
  statusTitle: string;
  progressLabel: string;
  scoreLabel: string | null;
  state: 'synced' | 'queued' | 'failed' | string;
  error: string | null;
  failure: 'transient' | 'login' | 'rejected' | string | null;
  statuses: Choice[];
  scores: Choice[];
}

export interface Ahead {
  tracker: TrackerId;
  progress: number;
  message: string;
}

export interface TitleTracking {
  owner: string;
  localId: number;
  kind: TrackKind;
  title: string;
  links: TrackLink[];
  trackers: TrackerInfo[];
  ahead: Ahead | null;
  localProgress: number;
}

export interface SearchHit {
  trackerId: number;
  remoteId: number;
  title: string;
  coverUrl: string | null;
  summary: string | null;
  format: string | null;
  year: number | null;
  total: number;
  status: string | null;
  url: string;
  ids: [string, string][];
  /** AniList's English title when it differs from `title` (`displayTitle`). */
  englishTitle?: string | null;
}

export interface LoginStart {
  url: string | null;
  userCode: string | null;
}

export interface LoginEvent {
  tracker: TrackerId;
  ok: boolean;
  error: string | null;
  username: string | null;
}

export interface TrackToast {
  owner: string;
  localId: number;
  title: string;
  detail: string;
  tone: string;
  undo: boolean;
}

export interface ImportReport {
  tracker: TrackerId;
  matched: number;
  unmatched: string[];
  listOnly: number;
}

/** One title of "Import from trackers", merged over the trackers that list it (`yorin_track::import`). */
export interface ImportItem {
  key: string;
  kind: TrackKind;
  /** The library status it lands in ("Reading", "Plan to watch", …). */
  bucket: string;
  title: string;
  names: string[];
  coverUrl: string | null;
  progress: number;
  ids: [string, string][];
  links: TrackEntry[];
}

export interface ImportPreview {
  items: ImportItem[];
  failed: string[];
}

export type ImportOutcome = 'added' | 'linked' | 'notFound';

export interface ImportResult {
  key: string;
  title: string;
  kind: TrackKind;
  outcome: ImportOutcome;
  owner: Owner | null;
  localId: number | null;
}

export interface ImportProgress {
  done: number;
  total: number;
  title: string;
}

export interface DashboardItem {
  owner: string;
  localId: number;
  kind: TrackKind;
  title: string;
  cover: string | null;
  inLibrary: boolean;
  links: TrackLink[];
  localProgress: number;
  localLabel: string;
  behindBy: number;
  lastActivity: number;
}

export interface Dashboard {
  items: DashboardItem[];
  trackers: TrackerInfo[];
  queued: number;
  failed: number;
  /** (day start ms, chapters, episodes), oldest first, 8 weeks. */
  activity: [number, number, number][];
}

/** A card from the media side, opened with `mediaApi.open`. */
export interface DiscoverMediaCard {
  provider: string;
  url: string;
  title: string;
  kind: 'anime' | 'tv' | 'movie';
  thumbnailUrl: string | null;
  year: number | null;
  mediaId: number | null;
  inLibrary: boolean;
  caption: string | null;
}

export interface DiscoverCard {
  title: string;
  /** AniList's English title when it differs from `title`; show cards through `displayTitle`. */
  englishTitle: string | null;
  cover: string | null;
  year: number | null;
  caption: string | null;
  summary: string | null;
  kind: TrackKind;
  card: DiscoverMediaCard | null;
  query: string;
  url: string;
  because: string | null;
}

export interface DiscoverRow {
  id: string;
  title: string;
  caption: string | null;
  items: DiscoverCard[];
}

export interface AiringSlot {
  at: number;
  episode: number;
  item: DiscoverCard;
}

export interface SeeAllOption {
  id: string;
  label: string;
}

/** A See all page's header and the filter capsules its row has (an empty list: no capsule). */
export interface SeeAllInfo {
  title: string;
  source: string;
  sorts: SeeAllOption[];
  kinds: SeeAllOption[];
  /** The row's own sort and type. */
  sort: string;
  kind: string;
  genres: SeeAllOption[];
  seasons: SeeAllOption[];
  formats: SeeAllOption[];
  /** The season and year the row opens with ("This season"). */
  season: string | null;
  year: number | null;
  years: number[];
  decades: number[];
  /** Picking a year clears the genre and the other way round. */
  exclusive: boolean;
}

/** null: the row's own setting. */
export interface SeeAllFilters {
  sort: string | null;
  kind: string | null;
  year: number | null;
  decade: number | null;
  genre: string | null;
  season: string | null;
  format: string | null;
  /** The time, format and genre filters are the user's: the row's preset no longer applies. */
  custom: boolean;
}

export interface SeeAllPage {
  items: DiscoverCard[];
  more: boolean;
  /** Rows the source sent; add-on catalogs skip the sum of these. */
  received: number;
}
