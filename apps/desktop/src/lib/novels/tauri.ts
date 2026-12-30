import { listen } from '@tauri-apps/api/event';
import { commands } from '$lib/ipc/bindings';
import type {
  NovelBookFileProgress,
  NovelFilterDef,
  NovelFilterOption,
  NovelSetting,
  NovelsApi,
} from './api';

/** The generated types are structurally the ones in `api.ts` (f64 comes out as `number | null`, never NaN). */
const cast = <T>(p: Promise<unknown>) => p as Promise<T>;
const done = async (p: Promise<unknown>) => void (await p);

function parse<T>(json: string, fallback: T): T {
  try {
    return JSON.parse(json) as T;
  } catch {
    return fallback;
  }
}

/** The Novels API over the tauri-specta commands (`src-tauri/src/novels/commands.rs`). */
export const tauriNovelsApi: NovelsApi = {
  repos: () => cast(commands.novelRepos()),
  addRepo: (url) => cast(commands.novelRepoAdd(url)),
  previewRepo: (url) => cast(commands.novelRepoPreview(url)),
  removeRepo: (url) => done(commands.novelRepoRemove(url)),
  refreshRepo: (url) => cast(commands.novelRepoRefresh(url)),
  catalog: (reload) => cast(commands.novelCatalog(reload)),
  installPlugin: (repository, pluginId) => cast(commands.novelPluginInstall(repository, pluginId)),
  uninstallPlugin: (sourceId) => done(commands.novelPluginUninstall(sourceId)),
  sources: () => cast(commands.novelSources()),
  sourceFilters: async (sourceId) =>
    parse<Record<string, NovelFilterDef>>(await commands.novelSourceFilters(sourceId), {}),
  sourceSettings: async (sourceId) =>
    (await commands.novelSourceSettings(sourceId)).map((d) => {
      const def = parse<unknown>(d.default, null);
      return {
        key: d.key,
        label: d.label,
        type: d.kind as NovelSetting['type'],
        options: d.options,
        default: def,
        value: d.value === null ? def : parse<unknown>(d.value, def),
      };
    }),
  setSourceSetting: (sourceId, key, value) =>
    done(commands.novelSourceSettingSet(sourceId, key, JSON.stringify(value ?? null))),
  resetSourceSettings: (sourceId) => done(commands.novelSourceSettingsReset(sourceId)),
  browserHosts: (sourceId) => cast(commands.novelSourceBrowserHosts(sourceId)),
  setBrowserHost: (sourceId, host, enabled) =>
    done(commands.novelSourceBrowserHostSet(sourceId, host, enabled)),
  passCheck: (url) => commands.novelChallengeAuto(url),

  browse: (sourceId, page, latest, filters) =>
    cast(commands.novelBrowse(sourceId, page, latest, filters ? JSON.stringify(filters) : null)),
  search: (sourceId, query, page) => cast(commands.novelSearch(sourceId, query, page)),
  filterSuggestions: async (sourceId, key, query) =>
    parse<NovelFilterOption[]>(await commands.novelFilterSuggestions(sourceId, key, query), []),

  get: (id) => cast(commands.novelGet(id)),
  refresh: (id) => cast(commands.novelRefresh(id)),
  chapters: (id) => cast(commands.novelChapters(id)),
  contents: (novelId) => cast(commands.novelContents(novelId)),

  chapterOpen: (chapterId) => cast(commands.novelChapterOpen(chapterId)),
  savePosition: (chapterId, locator, progress, markRead, readMs) =>
    commands.novelSavePosition(chapterId, locator, progress, markRead, readMs),
  setChaptersRead: (ids, read) => done(commands.novelChaptersSetRead(ids, read)),
  setChaptersBookmark: (ids, bookmark) => done(commands.novelChaptersSetBookmark(ids, bookmark)),
  markPreviousRead: (chapterId) => done(commands.novelChaptersMarkPreviousRead(chapterId)),

  library: (kinds) => cast(commands.novelLibrary(kinds && kinds.length ? kinds : null)),
  setPinned: async (ids, pinned) => void (await commands.librarySetPinned('novel', ids, pinned)),
  setFavorite: (id, favorite, categoryIds) => done(commands.novelSetFavorite(id, favorite, categoryIds)),
  setKind: (id, kind) => done(commands.novelSetKind(id, kind)),
  removeFromLibrary: (ids) => done(commands.novelLibraryRemove(ids)),
  categories: () => cast(commands.novelCategories()),
  createCategory: (name) => cast(commands.novelCategoryCreate(name)),
  renameCategory: (id, name) => done(commands.novelCategoryRename(id, name)),
  deleteCategory: (id) => done(commands.novelCategoryDelete(id)),
  reorderCategories: (ids) => done(commands.novelCategoriesReorder(ids)),
  setCategories: (novelIds, categoryIds) => done(commands.novelSetCategories(novelIds, categoryIds)),

  history: (limit) => cast(commands.novelHistory(limit)),
  removeHistory: (novelId) => done(commands.novelHistoryRemove(novelId)),
  clearHistory: () => done(commands.novelHistoryClear()),
  updates: (days, limit) => cast(commands.novelUpdates(days, limit)),

  importBooks: (paths) => cast(commands.novelImport(paths)),
  removeBook: (id) => done(commands.novelRemoveBook(id)),

  bookFiles: (novelId) => cast(commands.novelBookFiles(novelId)),
  bookFileDownload: (novelId, url) => cast(commands.novelBookFileDownload(novelId, url)),
  bookFileCancel: (novelId, url) => done(commands.novelBookFileCancel(novelId, url)),
  trace: (event, ok) => done(commands.novelTrace(event, ok ?? null)),
  importFont: (path) => commands.novelFontImport(path),
  fontUrl: async () => (await commands.novelFontLoad())?.url ?? null,
  clearFont: () => done(commands.novelFontClear()),
  openBookExternal: (novelId) => done(commands.novelBookOpenExternal(novelId)),
  revealBook: (novelId) => done(commands.novelBookReveal(novelId)),
  onBookFileProgress: (listener) =>
    listen<NovelBookFileProgress>('novel-bookfile-progress', (e) => listener(e.payload)),

  opdsServers: () => cast(commands.novelOpdsServers()),
  opdsServerSave: (sourceId, name, url, user, password) =>
    cast(commands.novelOpdsServerSave(sourceId, name, url, user, password)),
  opdsServerRemove: (sourceId) => done(commands.novelOpdsServerRemove(sourceId)),
  opdsFeed: (sourceId, url) => cast(commands.novelOpdsFeed(sourceId, url)),
  opdsSearch: (sourceId, query) => cast(commands.novelOpdsSearch(sourceId, query)),
  opdsAdd: (sourceId, feedUrl, entryId) => cast(commands.novelOpdsAdd(sourceId, feedUrl, entryId)),

  gutenbergList: (query, cursor) => cast(commands.novelGutenbergList(query, cursor)),
  gutenbergDetails: (number) => cast(commands.novelGutenbergDetails(number)),
  gutenbergAdd: (number) => cast(commands.novelGutenbergAdd(number)),

  bookSearch: (query) => cast(commands.novelBookSearch(query)),
  bookDiscover: (row) => cast(commands.novelBookDiscover(row)),
  copyPlaces: () => cast(commands.novelCopyPlaces()),
  findCopy: (place, book) => cast(commands.novelFindCopy(place.kind, place.sourceId, book)),
  attachBook: (novelId, book) => done(commands.novelAttachBook(novelId, book)),

  details: (novelId) => cast(commands.novelDetails(novelId)),
  detailsRefresh: (novelId) => cast(commands.novelDetailsRefresh(novelId)),
  detailsSearch: (novelId, query) => cast(commands.novelDetailsSearch(novelId, query)),
  detailsLink: (novelId, catalog, id) => cast(commands.novelDetailsLink(novelId, catalog, id)),
  coverModes: () => cast(commands.novelCoverModes()),
  setCoverMode: (sourceId, catalogFirst) => done(commands.novelCoverModeSet(sourceId, catalogFirst)),
  catalogCover: (novelId) => cast(commands.novelCatalogCover(novelId)),
  detailsUnlink: (novelId) => cast(commands.novelDetailsUnlink(novelId)),

  onChanged: (listener) => listen('novels-changed', () => listener()),
};
