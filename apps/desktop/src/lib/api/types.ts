/**
 * The manga API contract (M1). The Rust commands (`src-tauri/src/manga/*`, exported to `bindings.ts`) return
 * exactly these shapes; `index.ts` calls them in Tauri and `mock.ts` serves them in the browser.
 *
 * IDs: database rows (manga, chapter, category) are numbers; source IDs are decimal strings (they are 63-bit).
 * Times are Unix milliseconds. Images (`thumbnailUrl`, page `src`) are URLs the webview can load directly:
 * `yorin://…` (served by Rust with the source's headers and a disk cache) or `data:`/`http(s)` in mocks.
 */

export interface Repo {
  url: string;
  name: string;
  extensionCount: number;
  addedAt: number;
}

export interface ExtensionSource {
  id: string;
  name: string;
  lang: string;
  baseUrl: string;
}

export interface ExtensionInfo {
  pkg: string;
  name: string;
  lang: string;
  nsfw: boolean;
  versionCode: number;
  versionName: string;
  iconUrl: string | null;
  repoUrl: string;
  installed: boolean;
  installedVersion: number | null;
  hasUpdate: boolean;
  /** Why an installed script can't run (hash changed, newer host API, load error); null when fine. */
  broken: string | null;
  sources: ExtensionSource[];
}

export interface SourceInfo {
  id: string;
  name: string;
  lang: string;
  baseUrl: string;
  supportsLatest: boolean;
  /** The extension package, or "local" for the Local source. */
  pkg: string;
  iconUrl: string | null;
  nsfw: boolean;
  isLocal: boolean;
  /** A source on a Suwayomi server: the server's id and name (shown as "Suwayomi · <name>"). */
  serverId?: string | null;
  serverName?: string | null;
  /** An Aidoku source with a settings screen. */
  hasSettings?: boolean;
}

export interface MangaCard {
  id: number;
  sourceId: string;
  url: string;
  title: string;
  thumbnailUrl: string | null;
  inLibrary: boolean;
}

export interface BrowsePage {
  mangas: MangaCard[];
  hasNextPage: boolean;
}

/** Filters are the SDK's JSON (`getFilterList`), passed back unchanged with the user's state. */
export type FilterList = unknown[];

export type MangaStatus = 0 | 1 | 2 | 3 | 4 | 5 | 6; // unknown, ongoing, completed, licensed, finished, cancelled, hiatus

export interface MangaDetails {
  id: number;
  sourceId: string;
  sourceName: string;
  url: string;
  /** The page on the site, for "Open in browser". */
  webUrl: string | null;
  title: string;
  author: string | null;
  artist: string | null;
  description: string | null;
  genres: string[];
  status: number;
  thumbnailUrl: string | null;
  inLibrary: boolean;
  categoryIds: number[];
  initialized: boolean;
  lastUpdate: number | null;
  dateAdded: number | null;
  /** Chapters from these scanlators are hidden on this title (kept in the database and synced). */
  excludedScanlators: string[];
  hasCustomCover: boolean;
}

/** What the edit sheet changes on a title; empty or unchanged fields keep the source's value. */
export interface MangaInfoEdit {
  title: string | null;
  author: string | null;
  artist: string | null;
  description: string | null;
  genres: string[] | null;
  status: number | null;
}

/** The title as its source has it (the edit sheet's placeholders), and what the edit sheet may do. */
export interface MangaSourceInfo {
  title: string;
  author: string | null;
  artist: string | null;
  description: string | null;
  genres: string[];
  status: number;
  hasEdits: boolean;
  hasCustomCover: boolean;
  sourceCoverUrl: string | null;
  canChangeCover: boolean;
}

/** What saving the edit sheet does to the cover: keep it, use an image file, or go back to the source's. */
export type CoverChange = { kind: 'keep' } | { kind: 'set'; path: string } | { kind: 'reset' };

export interface Chapter {
  id: number;
  mangaId: number;
  url: string;
  name: string;
  scanlator: string | null;
  read: boolean;
  bookmark: boolean;
  lastPageRead: number;
  pagesLeft: number;
  /** -1 when unknown. */
  chapterNumber: number;
  /** 0 = newest (source order). */
  sourceOrder: number;
  dateUpload: number;
  dateFetch: number;
}

export interface LibraryEntry {
  id: number;
  sourceId: string;
  sourceName: string;
  /** The title's URL on its source; with the source id it names the series across devices. */
  url: string;
  title: string;
  author: string | null;
  thumbnailUrl: string | null;
  status: number;
  unread: number;
  readCount: number;
  bookmarks: number;
  total: number;
  /** When a chapter was last read (0 = never). */
  lastRead: number;
  /** Newest chapter fetch time (0 = none). */
  latestFetch: number;
  dateAdded: number;
  /** When the title was pinned to the top (ms on the sync clock); 0 or absent = not pinned. */
  pinnedAt?: number | null;
  lastUpdate: number;
  /** Empty = the default category. */
  categoryIds: number[];
  /** The source's genres (trimmed), for smart category rules. */
  genres: string[];
  /** Tracker entries: the tracker (`manga_sync.sync_id`) and its own status number. */
  tracks: { syncId: number; status: number }[];
}

export interface Category {
  id: number;
  name: string;
  sort: number;
  flags: number;
}

export interface HistoryEntry {
  chapterId: number;
  mangaId: number;
  mangaTitle: string;
  thumbnailUrl: string | null;
  chapterName: string;
  chapterNumber: number;
  lastPageRead: number;
  lastRead: number;
}

export interface UpdateEntry {
  chapterId: number;
  mangaId: number;
  mangaTitle: string;
  thumbnailUrl: string | null;
  chapterName: string;
  scanlator: string | null;
  read: boolean;
  bookmark: boolean;
  lastPageRead: number;
  dateFetch: number;
  dateUpload: number;
}

export interface LibraryUpdateError {
  mangaId: number;
  title: string;
  message: string;
}

export interface LibraryUpdateProgress {
  running: boolean;
  done: number;
  total: number;
  current: string | null;
  newChapters: number;
  /** Library titles the update rules left out (Settings › Library › Global update). */
  skipped: number;
  errors: LibraryUpdateError[];
  finishedAt: number | null;
}

/**
 * A title's update schedule (the phone's fetch interval): days between checks (negative = set by the user, 0 = not
 * worked out yet) and when its next release is expected (ms).
 */
export interface UpdateSchedule {
  fetchInterval: number;
  nextUpdate: number | null;
}

/** One library title in "What gets updated": checked by a full update (`skip` null) or left out, and why. */
export interface UpdatePreviewEntry {
  entry: LibraryEntry;
  /** Set to "never update this". */
  never: boolean;
  /** `excludedCategory`, `notIncluded`, `onlyFetchOnce`, `completed`, `trackerFinished`, `hasUnread`, `notStarted`, `outsideRelease`. */
  skip: string | null;
}

/** When a library title's chapters came out (ms), for its release rhythm. */
export interface ReleaseDates {
  mangaId: number;
  dates: number[];
}

export interface ReaderPage {
  index: number;
  src: string;
  width?: number | null;
  height?: number | null;
}

export interface ReaderChapterInfo {
  id: string;
  mangaId: string;
  mangaTitle: string;
  name: string;
  number?: number | null;
  scanlator?: string | null;
  lastPageRead: number;
  read: boolean;
  bookmarks: number[];
}

export interface ReaderOpenResult {
  chapter: ReaderChapterInfo;
  pages: ReaderPage[];
  prev?: ReaderChapterInfo | null;
  next?: ReaderChapterInfo | null;
}

export interface BackupPreview {
  mangas: number;
  libraryMangas: number;
  chapters: number;
  categories: number;
  history: number;
  tracks: number;
  sources: number;
  anime: number;
  episodes: number;
  appId: string | null;
}

export interface RestoreOptions {
  manga: boolean;
  media: boolean;
  settings: boolean;
}

export interface RestoreSummary {
  mangas: number;
  chapters: number;
  categories: number;
  history: number;
  tracks: number;
  anime: number;
  episodes: number;
  /** Set when the file was a Paperback backup. */
  paperback?: PaperbackOutcome | null;
}

/** A restored Paperback backup: the counts and each Paperback source's titles to connect. */
export interface PaperbackOutcome {
  titles: number;
  categories: number;
  chapters: number;
  read: number;
  sources: PaperbackSource[];
}

export interface PaperbackSource {
  /** The placeholder source id the titles are stored under. */
  id: string;
  name: string;
  titles: number;
  /** The installed source with the same name: the suggested migration target. */
  installedId: string | null;
  installedName: string | null;
}

export interface ExportOptions {
  categories: boolean;
  chapters: boolean;
  history: boolean;
  tracking: boolean;
  media: boolean;
  fullEpisodeLists: boolean;
}

export interface LocalImportResult {
  added: number;
  titles: string[];
  skipped: string[];
}

/** Errors cross IPC tagged, so a screen can show the right affordance (e.g. the challenge banner). */
export type ApiError =
  | { kind: 'Challenge'; message: { host: string; url: string } }
  | { kind: 'Blocked'; message: { host: string; url: string } }
  | { kind: 'Source'; message: string }
  | { kind: 'Timeout'; message: string }
  | { kind: 'Network'; message: string }
  | { kind: 'NotFound'; message: string }
  | { kind: 'Integrity'; message: string }
  | { kind: 'Io'; message: string }
  | { kind: 'Db'; message: string }
  | { kind: 'Backup'; message: string }
  | { kind: 'Settings'; message: string }
  | { kind: 'Player'; message: string };

/** One history entry (a chapter's last read and total reading time). */
export interface ReadingSession {
  mangaId: number;
  lastRead: number;
  timeRead: number;
}

/** A chapter's first finish (the habits log). */
export interface ChapterFinishRow {
  chapterId: number;
  mangaId: number;
  finishedAt: number;
  chapterName: string;
  chapterNumber: number;
}

/** Active reading time of one `YYYY-MM-DD` day. */
export interface ReadingDayRow {
  day: string;
  timeRead: number;
}

/** A series the reading history mentions. */
export interface StatsSeries {
  id: number;
  title: string;
  genre: string | null;
  status: number;
  thumbnailUrl: string | null;
  /** Every chapter read. */
  caughtUp: boolean;
}

/** One queued series for today's reading plan. */
export interface PlanSeries {
  key: string;
  mangaId: number;
  title: string;
  thumbnailUrl: string | null;
  unread: number;
  nextChapterId: number | null;
}

/** A chapter first finished in a window, with its series key. */
export interface PlanFinish {
  series: string;
  chapter: string;
}

/** One series' reading record. */
export interface SeriesReading {
  timeRead: number;
  finishTimes: number[];
  firstRead: number | null;
  lastRead: number | null;
}

/** What stats, habits, year in review and recaps are worked out from. */
export interface ReadingStatsData {
  sessions: ReadingSession[];
  finishes: ChapterFinishRow[];
  days: ReadingDayRow[];
  series: StatsSeries[];
}
