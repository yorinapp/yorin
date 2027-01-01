import type { RecommendedRow, SourceList, SourceRow } from '$lib/suggestions/types';
import type { PaceSample } from '$lib/manga/readingPace';
import type {
  BackupPreview,
  BrowsePage,
  Category,
  ReadingStatsData,
  ReadingDayRow,
  PlanSeries,
  PlanFinish,
  SeriesReading,
  Chapter,
  CoverChange,
  ExportOptions,
  ExtensionInfo,
  FilterList,
  HistoryEntry,
  LibraryEntry,
  LibraryUpdateProgress,
  ReleaseDates,
  UpdatePreviewEntry,
  UpdateSchedule,
  LocalImportResult,
  MangaDetails,
  MangaInfoEdit,
  MangaSourceInfo,
  ReaderOpenResult,
  Repo,
  RestoreOptions,
  RestoreSummary,
  SourceInfo,
  UpdateEntry,
} from './types';
import type { DiscoverCard } from '$lib/tracking/types';

/**
 * Everything the manga screens ask the core for. Implemented over tauri-specta commands (`tauri.ts`) and by
 * the browser mock (`mock.ts`). Methods reject with an `ApiError` (see types.ts).
 */
export interface MangaApi {
  // Repos and extensions
  repos(): Promise<Repo[]>;
  addRepo(url: string): Promise<Repo>;
  /** What a repo offers, without adding it. `url` is the address it would be added under. */
  previewRepo(url: string): Promise<{ url: string; name: string; extensions: ExtensionInfo[] }>;
  removeRepo(url: string): Promise<void>;
  /** Available (from every repo) and installed extensions, merged. `refresh` re-downloads the indexes. */
  extensions(refresh: boolean): Promise<ExtensionInfo[]>;
  installExtension(pkg: string, repoUrl: string): Promise<ExtensionInfo>;
  uninstallExtension(pkg: string): Promise<void>;

  // Sources and browsing
  sources(): Promise<SourceInfo[]>;
  popular(sourceId: string, page: number): Promise<BrowsePage>;
  latest(sourceId: string, page: number): Promise<BrowsePage>;
  search(sourceId: string, page: number, query: string, filters: FilterList | null): Promise<BrowsePage>;
  filters(sourceId: string): Promise<FilterList>;

  // Manga page
  manga(id: number): Promise<MangaDetails>;
  /** Details and chapters from the source, merged into the database (chapter sync). Returns new chapter count. */
  refreshManga(id: number): Promise<number>;
  chapters(mangaId: number): Promise<Chapter[]>;
  /** The title as its source has it, for the edit sheet. */
  mangaSourceInfo(id: number): Promise<MangaSourceInfo>;
  /** Saves the user's edits and cover change (only what differs from the source is kept). */
  saveMangaEdit(id: number, edit: MangaInfoEdit, cover: CoverChange): Promise<void>;
  /** Drops the edits and puts the source's values back. */
  resetMangaEdit(id: number): Promise<void>;
  /** A small preview (data URL) of an image file picked as a cover. */
  coverPreview(path: string): Promise<string>;
  /** Hides these scanlators' chapters on a title (empty shows all). */
  setExcludedScanlators(mangaId: number, names: string[]): Promise<void>;
  setFavorite(mangaId: number, favorite: boolean, categoryIds: number[]): Promise<void>;
  setChaptersRead(chapterIds: number[], read: boolean): Promise<void>;
  setChaptersBookmark(chapterIds: number[], bookmark: boolean): Promise<void>;
  /** Marks every chapter below this one (source order) read. */
  markPreviousRead(chapterId: number): Promise<void>;

  // Library
  library(): Promise<LibraryEntry[]>;
  /** FTS search over title/author/artist/genre/description; returns matching manga ids, best first. */
  searchLibrary(query: string): Promise<number[]>;
  categories(): Promise<Category[]>;
  createCategory(name: string): Promise<Category>;
  renameCategory(id: number, name: string): Promise<void>;
  deleteCategory(id: number): Promise<void>;
  reorderCategories(ids: number[]): Promise<void>;
  setMangaCategories(mangaIds: number[], categoryIds: number[]): Promise<void>;
  /** Pins titles to the top of the library, or unpins them. */
  setPinned(ids: number[], pinned: boolean): Promise<void>;
  removeFromLibrary(mangaIds: number[]): Promise<void>;

  // Source migration
  /** The chapter numbers (-1 = unknown) a title's source lists now, without storing them. */
  remoteChapters(mangaId: number): Promise<number[]>;
  /**
   * Moves (`replace`) or copies a library title onto the same series from another source (a stored search
   * result): syncs the target's chapters, then carries over what `flags` say (1 chapters, 2 categories, 4 tracking).
   * Returns the target's id.
   */
  migrateManga(fromId: number, toId: number, flags: number, replace: boolean): Promise<number>;

  // Reader
  openChapter(mangaId: number, chapterId: number): Promise<ReaderOpenResult>;
  saveProgress(chapterId: number, page: number, total: number, read: boolean): Promise<void>;
  setPageBookmarks(chapterId: number, pages: number[]): Promise<void>;

  // History and updates
  history(limit: number, offset: number, query: string): Promise<HistoryEntry[]>;
  /** The reading history, finishes, reading time per day and series behind stats, habits and recaps. */
  stats(): Promise<ReadingStatsData>;
  /** The Binge queue's series (`source\nurl` keys) that are in the library database, with their unread count. */
  planSeries(keys: string[]): Promise<PlanSeries[]>;
  /** Chapters first finished from `from` to `to` (ms), with their series keys. */
  planFinishes(from: number, to: number): Promise<PlanFinish[]>;
  seriesReading(mangaId: number): Promise<SeriesReading>;
  /** Active reading time of a chapter since the last report, by local `YYYY-MM-DD` day. */
  recordReadingTime(chapterId: number, days: ReadingDayRow[]): Promise<void>;
  /** A cover as a data URL (so a canvas stays clean), or null when there is none. */
  coverDataUrl(mangaId: number): Promise<string | null>;
  /** The reading lock's PIN, in the OS keychain. */
  pin: {
    exists(): Promise<boolean>;
    set(pin: string): Promise<void>;
    check(pin: string): Promise<boolean>;
    clear(): Promise<void>;
  };
  /** Bytes the downloads use, or null when unknown (browser). */
  downloadedBytes(): Promise<number | null>;
  removeHistory(chapterId: number): Promise<void>;
  clearHistory(): Promise<void>;
  /** The most recently read chapters with reading time, newest first (the personal reading pace). */
  readingPaceSamples(): Promise<PaceSample[]>;
  updates(limit: number, offset: number): Promise<UpdateEntry[]>;
  /** Checks the titles that are due (or one category's); `everything` checks every title regardless. */
  startLibraryUpdate(categoryId: number | null, everything?: boolean): Promise<void>;
  /** A title's update schedule; `setFetchInterval` sets it to every 1–28 days, or 0 for the estimate. */
  updateSchedule(mangaId: number): Promise<UpdateSchedule>;
  setFetchInterval(mangaId: number, days: number): Promise<UpdateSchedule>;
  /** What a full update checks and skips (Settings › Library › Global update), every library title. */
  updatePreview(): Promise<UpdatePreviewEntry[]>;
  /** "Never update this" / "Always update" on a title. */
  setNeverUpdate(mangaId: number, never: boolean): Promise<void>;
  /** When each library title's chapters came out. */
  releaseDates(): Promise<ReleaseDates[]>;
  /** Stored titles outside the library for series keys (`source\nurl`), for the queue and top lists. */
  storedSeries(keys: string[]): Promise<LibraryEntry[]>;
  /** AniList's recommendations for a title ("More like this"); rejects when AniList can't be reached. */
  recommendations(mangaId: number, title: string): Promise<DiscoverCard[]>;
  /** Suggestions › From <source>: the series' own source, searched by keywords (1-day cache; `force` skips it). */
  suggestionsSource(mangaId: number, force?: boolean): Promise<SourceRow>;
  /** The full From <source> list; `more` asks the next page of each search first, `force` starts over. */
  suggestionsSourceFull(mangaId: number, more?: boolean, force?: boolean): Promise<SourceList>;
  /** Suggestions › Recommended: AniList, MangaUpdates and MyAnimeList merged; `mangaId` supplies tracker ids. */
  suggestionsRecommended(
    kind: 'manga' | 'anime',
    mangaId: number | null,
    title: string,
    altTitles: string[],
    force?: boolean,
  ): Promise<RecommendedRow>;
  libraryUpdateStatus(): Promise<LibraryUpdateProgress>;
  /** Progress events while an update runs; returns an unsubscribe function. */
  onLibraryUpdate(listener: (progress: LibraryUpdateProgress) => void): Promise<() => void>;
  /** Fires after any write that changes library data (restore, update job, favourites…). */
  onLibraryChanged(listener: () => void): Promise<() => void>;

  // Backups (paths come from the native file dialogs or drag and drop)
  previewBackup(path: string): Promise<BackupPreview>;
  restoreBackup(path: string, options: RestoreOptions): Promise<RestoreSummary>;
  exportBackup(path: string, options: ExportOptions): Promise<void>;

  // Local source and import
  importLocal(paths: string[]): Promise<LocalImportResult>;

  // Native helpers
  /** Open/save dialogs; null when cancelled. Filters are extensions without dots. */
  pickFile(title: string, extensions: string[]): Promise<string | null>;
  pickFolder(title: string): Promise<string | null>;
  saveFile(title: string, defaultName: string): Promise<string | null>;
  /** The visible challenge window for a Cloudflare check; resolves when the user closes it. */
  openChallenge(url: string): Promise<boolean>;
  openExternal(url: string): Promise<void>;
}
