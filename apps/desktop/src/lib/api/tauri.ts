import { listen } from '@tauri-apps/api/event';
import { isTauri } from '$lib/platform';
import { commands } from '$lib/ipc/bindings';
import { setReaderSource } from '$lib/reader/source';
import type { ReaderDataSource } from '$lib/reader/types';
import type { MangaApi } from './api';
import type { FilterList, LibraryUpdateProgress, ReaderOpenResult } from './types';

/** f64 fields come out of specta as `number | null` (NaN); the core never sends NaN, so the shapes are the same. */
const cast = <T>(p: Promise<unknown>) => p as Promise<T>;

/**
 * The manga API over the tauri-specta commands (`src-tauri/src/manga/commands.rs`). The generated types are
 * structurally the ones in `types.ts`; errors reject with the tagged `AppError` (`ApiError`).
 */
export const tauriApi: MangaApi = {
  repos: () => cast(commands.reposList()),
  addRepo: (url) => cast(commands.repoAdd(url)),
  previewRepo: (url) => cast(commands.repoPreview(url)),
  removeRepo: async (url) => void (await commands.repoRemove(url)),
  extensions: (refresh) => cast(commands.extensionsList(refresh)),
  installExtension: (pkg, repoUrl) => cast(commands.extensionInstall(pkg, repoUrl)),
  uninstallExtension: async (pkg) => void (await commands.extensionUninstall(pkg)),

  sources: () => commands.sourcesList(),
  popular: (sourceId, page) => commands.sourcePopular(sourceId, page),
  latest: (sourceId, page) => commands.sourceLatest(sourceId, page),
  search: (sourceId, page, query, filters) =>
    commands.sourceSearch(sourceId, page, query, filters ? JSON.stringify(filters) : null),
  filters: async (sourceId) => JSON.parse(await commands.sourceFilters(sourceId)) as FilterList,

  manga: (id) => commands.mangaGet(id),
  refreshManga: (id) => commands.mangaRefresh(id),
  chapters: (mangaId) => cast(commands.mangaChapters(mangaId)),
  mangaSourceInfo: (id) => commands.mangaSourceInfo(id),
  saveMangaEdit: async (id, edit, cover) => void (await commands.mangaEditSave(id, edit, cover)),
  resetMangaEdit: async (id) => void (await commands.mangaEditReset(id)),
  coverPreview: (path) => commands.coverPreview(path),
  setExcludedScanlators: async (mangaId, names) =>
    void (await commands.mangaSetExcludedScanlators(mangaId, names)),
  setFavorite: async (mangaId, favorite, categoryIds) =>
    void (await commands.mangaSetFavorite(mangaId, favorite, categoryIds)),
  setChaptersRead: async (ids, read) => void (await commands.chaptersSetRead(ids, read)),
  setChaptersBookmark: async (ids, bookmark) => void (await commands.chaptersSetBookmark(ids, bookmark)),
  markPreviousRead: async (chapterId) => void (await commands.chaptersMarkPreviousRead(chapterId)),

  library: () => cast(commands.libraryList()),
  searchLibrary: (query) => commands.librarySearch(query),
  categories: () => commands.categoriesList(),
  createCategory: (name) => commands.categoryCreate(name),
  renameCategory: async (id, name) => void (await commands.categoryRename(id, name)),
  deleteCategory: async (id) => void (await commands.categoryDelete(id)),
  reorderCategories: async (ids) => void (await commands.categoriesReorder(ids)),
  setPinned: async (ids, pinned) => void (await commands.librarySetPinned('manga', ids, pinned)),
  setMangaCategories: async (mangaIds, categoryIds) =>
    void (await commands.mangaSetCategories(mangaIds, categoryIds)),
  removeFromLibrary: async (mangaIds) => void (await commands.libraryRemove(mangaIds)),

  remoteChapters: (mangaId) => cast(commands.mangaRemoteChapters(mangaId)),
  migrateManga: (fromId, toId, flags, replace) => commands.mangaMigrate(fromId, toId, flags, replace),

  openChapter: async (mangaId, chapterId) =>
    (await commands.readerOpen(mangaId, chapterId)) as unknown as ReaderOpenResult,
  saveProgress: async (chapterId, page, total, read) =>
    void (await commands.readerSaveProgress(chapterId, page, total, read)),
  setPageBookmarks: async (chapterId, pages) => void (await commands.readerSetBookmarks(chapterId, pages)),

  history: (limit, offset, query) => cast(commands.historyList(limit, offset, query)),
  stats: () => cast(commands.statsData()),
  planSeries: (keys) => cast(commands.planSeries(keys)),
  planFinishes: (from, to) => cast(commands.planFinishes(from, to)),
  seriesReading: (mangaId) => cast(commands.seriesReading(mangaId)),
  recordReadingTime: async (chapterId, days) => void (await commands.readingTimeRecord(chapterId, days)),
  coverDataUrl: (mangaId) => commands.coverDataUrl(mangaId).catch(() => null),
  pin: {
    exists: () => commands.habitPinExists(),
    set: async (pin) => void (await commands.habitPinSet(pin)),
    check: (pin) => commands.habitPinCheck(pin),
    clear: async () => void (await commands.habitPinClear()),
  },
  downloadedBytes: async () => (await commands.downloadsStorage()).usedBytes,
  removeHistory: async (chapterId) => void (await commands.historyRemove(chapterId)),
  clearHistory: async () => void (await commands.historyClear()),
  readingPaceSamples: () => cast(commands.readingPaceSamples()),
  updates: (limit, offset) => cast(commands.updatesList(limit, offset)),
  startLibraryUpdate: async (categoryId, everything) =>
    void (await commands.libraryUpdateStart(categoryId, everything ?? false)),
  updateSchedule: (mangaId) => commands.mangaUpdateSchedule(mangaId),
  setFetchInterval: (mangaId, days) => commands.mangaSetFetchInterval(mangaId, days),
  updatePreview: () => cast(commands.libraryUpdatePreview()),
  setNeverUpdate: async (mangaId, never) => void (await commands.mangaSetNeverUpdate(mangaId, never)),
  releaseDates: () => cast(commands.libraryReleaseDates()),
  storedSeries: (keys) => cast(commands.libraryStoredSeries(keys)),
  recommendations: (mangaId, title) => cast(commands.mangaRecommendations(mangaId, title)),
  suggestionsSource: (mangaId, force = false) => cast(commands.suggestionsSource(mangaId, force)),
  suggestionsSourceFull: (mangaId, more = false, force = false) =>
    cast(commands.suggestionsSourceFull(mangaId, more, force)),
  suggestionsRecommended: (kind, mangaId, title, altTitles, force = false) =>
    cast(commands.suggestionsRecommended(kind, mangaId, title, altTitles, force)),
  libraryUpdateStatus: () => commands.libraryUpdateStatus(),
  onLibraryUpdate: (listener) => listen<LibraryUpdateProgress>('library-update', (e) => listener(e.payload)),
  onLibraryChanged: (listener) => listen('library-changed', () => listener()),

  previewBackup: (path) => commands.backupPreview(path),
  restoreBackup: (path, options) => commands.backupRestore(path, options),
  exportBackup: async (path, options) => void (await commands.backupExport(path, options)),

  importLocal: (paths) => commands.localImport(paths),

  pickFile: (title, extensions) => commands.dialogPickFile(title, extensions),
  pickFolder: (title) => commands.dialogPickFolder(title),
  saveFile: (title, defaultName) => commands.dialogSaveFile(title, defaultName),
  openChallenge: (url) => commands.challengeOpen(url),
  openExternal: async (url) => void (await commands.openExternal(url)),
};

/** The reader's data source over the same commands (ids cross as strings in the reader's types). */
export const tauriReaderSource: ReaderDataSource = {
  open: (mangaId, chapterId) =>
    tauriApi.openChapter(Number(mangaId), Number(chapterId)) as unknown as ReturnType<
      ReaderDataSource['open']
    >,
  saveProgress: (chapterId, page, total, read) => tauriApi.saveProgress(Number(chapterId), page, total, read),
  setBookmarks: (chapterId, pages) => tauriApi.setPageBookmarks(Number(chapterId), pages),
  recordTime: (chapterId, days) => tauriApi.recordReadingTime(Number(chapterId), days),
  closed: (chapterId) => {
    void commands.continueOnReaderClosed(Number(chapterId)).catch(() => {});
    void commands.discordReaderClosed().catch(() => {});
  },
};

if (isTauri) setReaderSource(tauriReaderSource);
