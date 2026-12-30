/**
 * The Novels API the screens use (`docs/NOVELS_PLAN.md`). Implemented over the tauri-specta commands in
 * `src-tauri/src/novels/commands.rs` (`tauri.ts`) and by the browser mock (`mock.ts`). Methods reject with the tagged
 * `ApiError`; a Cloudflare check is `{kind: 'Challenge', message: {host, url}}`: open the existing `challenge_open`
 * window for `url` (manga's `api.openChallenge`) and retry, never solve it automatically.
 *
 * Ids: source ids are text (they pass 2^53), row ids numbers, times ms since the epoch. Chapter downloads use the
 * shared downloads API with kind `'novel'` (`downloads_enqueue('novel', chapterIds)`, `downloads_for('novel',
 * novelId)`, `downloads_delete_title('novel', novelId)`); `NovelChapter.downloaded` says which read offline.
 */

/** `web` (plugin), `light` (plugin or EPUB, tagged by the user) or `book` (EPUB). Only labels and filters differ. */
/** A finished book-file download (`docs/NOVELS_PLAN.md`, "The book takes the page's place"). */
export interface NovelBookFileDownloaded {
  book: Novel;
  /** The novel had no chapters of its own: the book took its place in the library (and in the navigation). */
  replaced: boolean;
}

export type NovelKind = 'web' | 'light' | 'book';

export interface NovelRepo {
  url: string;
  name: string;
}

/** A plugin a repository offers, with what is installed. */
export interface NovelPlugin {
  sourceId: string;
  pluginId: string;
  name: string;
  site: string;
  lang: string;
  version: string;
  iconUrl: string | null;
  repository: string;
  installed: boolean;
  installedVersion: string | null;
  hasUpdate: boolean;
}

export interface NovelRepoFailure {
  repository: string;
  message: string;
  /** The browser check behind the failure: its row offers "Pass the check" at this address. */
  check?: string | null;
}

export interface NovelCatalog {
  plugins: NovelPlugin[];
  failures: NovelRepoFailure[];
}

/** An installed plugin, ready to browse. */
export interface NovelSource {
  sourceId: string;
  pluginId: string;
  name: string;
  site: string;
  lang: string;
  version: string;
  iconUrl: string | null;
  hasPages: boolean;
  hasFilters: boolean;
  /** The plugin declares `pluginSettings` (read from `describe()`, not the repository's flag). */
  hasSettings: boolean;
}

/** One declared plugin setting with its current value (the saved one, else the declared default). */
export interface NovelSetting {
  key: string;
  label: string;
  /** Unknown plugin types arrive as `Text`. */
  type: 'Text' | 'Switch' | 'Select' | 'CheckboxGroup';
  options: { label: string; value: string }[];
  value: unknown;
  default: unknown;
}

/** A plugin whose file changed on disk or no longer loads: not run until installed again. */
export interface NovelBrokenPlugin {
  sourceId: string;
  name: string;
  reason: string;
}

export interface NovelSources {
  installed: NovelSource[];
  broken: NovelBrokenPlugin[];
}

export interface NovelFilterOption {
  label: string;
  value: string;
}

/**
 * One filter as the plugin declares it. `type` is LNReader's: `Picker` (value string), `Switch` (boolean), `Text`
 * (string; `autocomplete` asks `filterSuggestions`), `CheckboxGroup` (string[]), `XCheckbox` ({include, exclude}).
 */
export interface NovelFilterDef {
  type: 'Picker' | 'Switch' | 'Text' | 'CheckboxGroup' | 'XCheckbox' | string;
  label: string;
  value: unknown;
  options?: NovelFilterOption[];
  autocomplete?: boolean;
}

/** The filters the user changed: `{key: {type, value}}`. Keys left out use the plugin's defaults. */
export type NovelFilterValues = Record<string, { type: string; value: unknown }>;

/** A browse or search result. The novel is already stored (`novelId`), so its page opens at once. */
export interface NovelCard {
  novelId: number;
  sourceId: string;
  url: string;
  title: string;
  coverUrl: string | null;
  inLibrary: boolean;
}

export interface Novel {
  id: number;
  sourceId: string;
  sourceName: string | null;
  kind: NovelKind;
  /** The plugin's path, or a book's `sha256:<hex>`. */
  url: string;
  title: string;
  author: string | null;
  artist: string | null;
  description: string | null;
  genres: string[];
  /** 1 ongoing, 2 completed, 3 licensed, 4 publishing finished, 5 cancelled, 6 on hiatus, 0 unknown. */
  status: number;
  coverUrl: string | null;
  favorite: boolean;
  initialized: boolean;
  dateAdded: number;
  lastUpdate: number;
  categoryIds: number[];
  /** The page on the plugin's site ("Open in browser"); null for books. */
  webUrl: string | null;
  /** A book whose file is gone: show "File missing: import it again". */
  fileMissing: boolean;
  /** The source offers whole-book files (EPUB or PDF) for its novels: show "Download book". */
  hasBookFiles: boolean;
  /** A book's stored file format (`epub`, `pdf`, `mobi`, `fb2.zip`, ...); null for a web novel. Not epub/pdf: open it in another app. */
  fileFormat: string | null;
}

/** One whole-book file a plugin offers for a novel. */
export interface NovelBookFile {
  url: string;
  /** The plugin's hint or the url's extension; null: show "File". The content decides after the download. */
  format: string | null;
  name: string;
  /** Bytes, when the plugin says. */
  size: number | null;
}

/** Progress of a book file download (a fraction when `total` is known, else the bytes so far). */
export interface NovelBookFileProgress {
  novelId: number;
  url: string;
  /** preparing | checking | waiting | resolving | downloading (a core that predates it sends none: downloading). */
  phase?: string | null;
  /** The plugin's own short plain text while it resolves the file ("Waiting for the download link"). */
  message?: string | null;
  /** The plugin's countdown, whole seconds 0..60. */
  remainingSeconds?: number | null;
  received: number;
  total: number | null;
}

export interface NovelRefresh {
  novel: Novel;
  /** New chapters (0 on the first fetch). */
  added: number;
}

export interface NovelChapter {
  id: number;
  novelId: number;
  url: string;
  name: string;
  number: number | null;
  volume: number | null;
  /** Place in the source's list, 0 first. */
  order: number;
  dateUpload: number;
  dateFetch: number;
  read: boolean;
  bookmark: boolean;
  /** The saved position, a locator JSON `{chapter, block, offset, progression}`. */
  locator: string | null;
  /** 0..1 inside the chapter. */
  progress: number;
  lastRead: number;
  downloaded: boolean;
}

/**
 * A chapter ready for the reader frame. Load `readerUrl` in an iframe; the frame relays the reader's bridge over
 * `postMessage`: the page sends `{target: 'novel-reader', message}` to `frame.contentWindow` and receives
 * `{source: 'novel-reader', message}` from it (`shared/novel-reader/README.md` has the messages). Send `open` with
 * `html`, `baseUrl`, `chapter: chapterKey`, `title: chapter.name` and `locator` (parsed from the JSON).
 */
export interface NovelChapterOpen {
  chapter: NovelChapter;
  novelId: number;
  novelTitle: string;
  kind: NovelKind;
  html: string;
  baseUrl: string | null;
  /** An EPUB chapter's own CSS (the reader's `open.css`); empty for the rest. */
  css: string;
  chapterKey: string;
  locator: string | null;
  fromDownload: boolean;
  previousId: number | null;
  nextId: number | null;
  /** 1-based place in the list, and the list's length. */
  index: number;
  total: number;
  readerUrl: string;
  /** `pdf` has no `html`: `PdfView` draws `pdfUrl` with pdf.js (`src/lib/novels/pdf.ts` has the position rules). */
  format: 'epub' | 'pdf';
  pdfUrl: string | null;
}

export interface NovelLibraryEntry {
  id: number;
  sourceId: string;
  sourceName: string | null;
  kind: NovelKind;
  title: string;
  author: string | null;
  coverUrl: string | null;
  status: number;
  /** Empty means the default category. */
  categoryIds: number[];
  total: number;
  unread: number;
  readCount: number;
  /** Unread chapters fetched after the novel was added and after it was last read. */
  newChapters: number;
  /** 0..1 over the chapters: read ones plus the progress of those in progress. */
  progress: number;
  dateAdded: number;
  /** When the title was pinned to the top (ms on the sync clock); 0 or absent = not pinned. */
  pinnedAt?: number | null;
  lastRead: number;
  latestFetch: number;
  fileMissing: boolean;
  /** `sha256:<hex>` for a book with a file, else the plugin's path. */
  url: string;
  /** The stored file's format; null for a web novel. */
  fileFormat: string | null;
}

export interface NovelCategory {
  id: number;
  name: string;
  sort: number;
}

export interface NovelHistoryItem {
  novelId: number;
  chapterId: number;
  kind: NovelKind;
  title: string;
  coverUrl: string | null;
  chapterName: string;
  chapterNumber: number | null;
  chapterRead: boolean;
  chapterProgress: number;
  lastRead: number;
  readDurationMs: number;
  url: string;
  fileFormat: string | null;
}

export interface NovelUpdateItem {
  novelId: number;
  chapterId: number;
  kind: NovelKind;
  title: string;
  coverUrl: string | null;
  chapterName: string;
  chapterNumber: number | null;
  dateFetch: number;
  dateUpload: number;
  read: boolean;
  bookmark: boolean;
  downloaded: boolean;
}

export interface NovelImportResult {
  imported: Novel[];
  /** How many of them were imported before (their file is back if it was missing). */
  already: number;
  errors: string[];
}

/** An OPDS server the user added. The password is in the OS keychain and never comes back; `hasPassword` says one is saved. */
export interface NovelOpdsServer {
  sourceId: string;
  name: string;
  /** The catalog's start page, as saved. */
  url: string;
  host: string;
  user: string;
  hasPassword: boolean;
}

export interface NovelOpdsSaved {
  server: NovelOpdsServer;
  /** The server did not answer as a catalog (it is saved all the same, to be edited). */
  warning: string | null;
}

export interface NovelNavLink {
  title: string;
  href: string;
  summary: string | null;
}

/** A book in a catalog (an OPDS server, or Project Gutenberg where `id` is the ebook number). */
export interface NovelPublication {
  id: string;
  title: string;
  authors: string[];
  summary: string | null;
  language: string | null;
  coverUrl: string | null;
  /** What can be downloaded: `EPUB`, `PDF`. */
  formats: string[];
  canDownload: boolean;
  inLibrary: boolean;
  novelId: number | null;
}

export interface NovelOpdsGroup {
  title: string;
  href: string | null;
  navigation: NovelNavLink[];
  publications: NovelPublication[];
}

export interface NovelOpdsFeed {
  /** The page's address: pass it back to `opdsAdd`. */
  url: string;
  title: string;
  navigation: NovelNavLink[];
  publications: NovelPublication[];
  groups: NovelOpdsGroup[];
  next: string | null;
  previous: string | null;
  canSearch: boolean;
}

export interface NovelGutenbergPage {
  items: NovelPublication[];
  /** Pass it back as `cursor` for the next page; null at the end. */
  next: string | null;
}

/**
 * A book as the catalogues (Open Library, Google Books, AniList light novels) describe it. Ids are the ones saved with
 * a copy (`novel_external_id`): `openlibrary`, `isbn`, `anilist`.
 */
export interface NovelBook {
  title: string;
  authors: string[];
  year: number | null;
  coverUrl: string | null;
  description: string | null;
  isbn: string | null;
  openlibrary: string | null;
  google: string | null;
  anilist: string | null;
  /** AniList lists it as a light novel: the library tags it as one. */
  lightNovel: boolean;
}

/** What a catalog knows about a work (`docs/NOVELS_PLAN.md`, "Details from catalogs"). The cover goes through the app's image route. */
/** An entry of a book's table of contents; `words` become minutes at the reader's pace (`contents.ts`). */
export interface NovelContentsNode {
  title: string;
  chapterId: number | null;
  href: string;
  level: number;
  words: number;
  readState: 'read' | 'current' | 'unread' | string;
  progress: number;
  children: NovelContentsNode[];
}

export interface NovelDetails {
  /** `openlibrary`, `googlebooks` or `anilist`. */
  catalog: string;
  catalogName: string;
  id: string;
  title: string;
  authors: string[];
  year: number | null;
  coverUrl: string | null;
  description: string | null;
  genres: string[];
  /** 0 to 5. */
  rating: number | null;
  ratingCount: number | null;
  pages: number | null;
  publisher: string | null;
  series: { name: string; position: number | null } | null;
  isbn: string | null;
  linkUrl: string | null;
}

/**
 * `linked` (details shown), `none` (no good match: "Find details"), `unlinked` (the user unlinked) or `error` (the
 * catalog did not answer: a quiet retry). `stale`: refresh in the background with `detailsRefresh`.
 */
export interface NovelDetailsView {
  status: 'linked' | 'none' | 'unlinked' | 'error';
  manual: boolean;
  details: NovelDetails | null;
  stale: boolean;
  message: string | null;
}

export interface NovelDetailsResults {
  /** The likeliest match for the entry first. */
  results: NovelDetails[];
  failed: string[];
}

export interface NovelBookResults {
  books: NovelBook[];
  /** Catalogues that did not answer; the rest still count. */
  failed: string[];
}

/** Where "Find a copy" looks: Project Gutenberg, an OPDS server or an installed plugin. */
export interface NovelCopyPlace {
  kind: 'gutenberg' | 'opds' | 'plugin';
  sourceId: string;
  name: string;
}

/** A result of one place that is the book looked for. */
export interface NovelCopy {
  kind: 'gutenberg' | 'opds' | 'plugin';
  sourceId: string;
  sourceName: string;
  /** Gutenberg: the ebook number; OPDS: the entry id; plugin: the novel's path. */
  id: string;
  /** OPDS: the catalog page it was found on (`opdsAdd` names the entry by it). */
  feedUrl: string | null;
  title: string;
  authors: string[];
  coverUrl: string | null;
  formats: string[];
  canAdd: boolean;
  inLibrary: boolean;
  novelId: number | null;
}

export interface NovelsApi {
  // Repositories and plugins. Yorin ships no repository: users add them by URL.
  repos(): Promise<NovelRepo[]>;
  addRepo(url: string): Promise<NovelRepo>;
  /** What a repo offers, without adding it. */
  previewRepo(url: string): Promise<{ url: string; name: string; plugins: NovelPlugin[] }>;
  removeRepo(url: string): Promise<void>;
  refreshRepo(url: string): Promise<NovelRepo>;
  /** Everything the repositories offer merged with what is installed; `reload` asks the repositories again. */
  catalog(reload: boolean): Promise<NovelCatalog>;
  /** Installs a plugin, or updates it to the repository's version. */
  installPlugin(repository: string, pluginId: string): Promise<NovelSource>;
  /** Removes it and its stored data; its novels stay in the library. */
  uninstallPlugin(sourceId: string): Promise<void>;
  sources(): Promise<NovelSources>;
  sourceFilters(sourceId: string): Promise<Record<string, NovelFilterDef>>;
  /** The plugin's declared settings in declared order with their current values. */
  sourceSettings(sourceId: string): Promise<NovelSetting[]>;
  setSourceSetting(sourceId: string, key: string, value: unknown): Promise<void>;
  /** Forgets every saved value: the declared defaults apply again. */
  resetSourceSettings(sourceId: string): Promise<void>;
  /** The hosts the source asked for and their "Load through browser" switch. */
  browserHosts(sourceId: string): Promise<NovelBrowserHost[]>;
  setBrowserHost(sourceId: string, host: string, enabled: boolean): Promise<void>;
  /** A check that may pass by itself: true when the hidden web view got past it and the call can be retried. */
  passCheck(url: string): Promise<boolean>;

  // Browse
  /** Popular (or `latest`) novels, 1-based `page`; an empty list is the end. */
  browse(sourceId: string, page: number, latest: boolean, filters?: NovelFilterValues): Promise<NovelCard[]>;
  search(sourceId: string, query: string, page: number): Promise<NovelCard[]>;
  filterSuggestions(sourceId: string, key: string, query: string): Promise<NovelFilterOption[]>;

  // Details and chapters
  get(id: number): Promise<Novel>;
  /** Fetches details and the chapter list from the plugin and merges them. Books answer as they are. */
  refresh(id: number): Promise<NovelRefresh>;
  /** In the source's order (first item first). */
  chapters(id: number): Promise<NovelChapter[]>;
  /** A book's table of contents (an EPUB's own, else its spine); empty for a PDF and for web novels. */
  contents(novelId: number): Promise<NovelContentsNode[]>;

  // Reading
  chapterOpen(chapterId: number): Promise<NovelChapterOpen>;
  /** One position write (not while reading incognito). `markRead` never un-reads. Resolves to whether it is read. */
  savePosition(
    chapterId: number,
    locator: string | null,
    progress: number,
    markRead: boolean,
    readMs: number,
  ): Promise<boolean>;
  setChaptersRead(chapterIds: number[], read: boolean): Promise<void>;
  setChaptersBookmark(chapterIds: number[], bookmark: boolean): Promise<void>;
  /** Every chapter before this one in the source's order. */
  markPreviousRead(chapterId: number): Promise<void>;

  // Library
  /** Every kind when `kinds` is empty or omitted. */
  library(kinds?: NovelKind[]): Promise<NovelLibraryEntry[]>;
  setFavorite(id: number, favorite: boolean, categoryIds: number[]): Promise<void>;
  /** Pins titles to the top of the library, or unpins them. */
  setPinned(ids: number[], pinned: boolean): Promise<void>;
  /** The user's tag; labels and filters only. */
  setKind(id: number, kind: NovelKind): Promise<void>;
  removeFromLibrary(ids: number[]): Promise<void>;
  categories(): Promise<NovelCategory[]>;
  createCategory(name: string): Promise<NovelCategory>;
  renameCategory(id: number, name: string): Promise<void>;
  deleteCategory(id: number): Promise<void>;
  reorderCategories(ids: number[]): Promise<void>;
  /** Replaces the categories of each novel. */
  setCategories(novelIds: number[], categoryIds: number[]): Promise<void>;

  // History and updates
  history(limit: number): Promise<NovelHistoryItem[]>;
  /** Clears one novel's history; read marks stay. */
  removeHistory(novelId: number): Promise<void>;
  clearHistory(): Promise<void>;
  updates(days: number, limit: number): Promise<NovelUpdateItem[]>;

  // Books
  /** Keeps a TTF, OTF, WOFF or WOFF2 file (pick with `dialog_pick_file`) as the reader's custom font; resolves with its family name. */
  importFont(path: string): Promise<string>;
  /** The custom font as a data URL, or null when none is imported. */
  fontUrl(): Promise<string | null>;
  clearFont(): Promise<void>;

  /** Imports EPUB and PDF files by path (pick with `dialog_pick_file`, extensions `epub`, `pdf`). */
  importBooks(paths: string[]): Promise<NovelImportResult>;
  removeBook(id: number): Promise<void>;

  // Plugin book files (the runtime lists them, the core downloads and imports them; the webview never sees headers).
  /** The files the novel's source offers (needs `hasBookFiles`). May reject with a challenge. */
  bookFiles(novelId: number): Promise<NovelBookFile[]>;
  /**
   * Downloads one listed file and imports it as its own book; resolves with that book, and `replaced` when it took
   * the novel's place (a files-only entry left the library for it). Rejects when cancelled.
   */
  bookFileDownload(novelId: number, url: string): Promise<NovelBookFileDownloaded>;
  bookFileCancel(novelId: number, url: string): Promise<void>;
  /** One step of the download flow for the opt-in diagnostics trace (`YORIN_NOVEL_TRACE=1`); a no-op otherwise. */
  trace(event: string, ok?: boolean): Promise<void>;
  /** Opens a book's file (a format Yorin does not read) in the system's default app. */
  openBookExternal(novelId: number): Promise<void>;
  /** Shows a book's file in the file manager. */
  revealBook(novelId: number): Promise<void>;
  onBookFileProgress(listener: (p: NovelBookFileProgress) => void): Promise<() => void>;

  // OPDS servers (Calibre-Web, Kavita, Komga, Standard Ebooks, any OPDS 1.2 or 2.0 catalog). A failed request that
  // needs a sign-in rejects with a `Source` error whose message starts with `OPDS_AUTH_PREFIX`: offer "Edit server".
  opdsServers(): Promise<NovelOpdsServer[]>;
  /** Adds a server, or edits `sourceId`'s. `password` null keeps the saved one, '' clears it. */
  opdsServerSave(
    sourceId: string | null,
    name: string,
    url: string,
    user: string,
    password: string | null,
  ): Promise<NovelOpdsSaved>;
  /** Books already added stay in the library. */
  opdsServerRemove(sourceId: string): Promise<void>;
  /** A catalog page; null is the start page. */
  opdsFeed(sourceId: string, url: string | null): Promise<NovelOpdsFeed>;
  opdsSearch(sourceId: string, query: string): Promise<NovelOpdsFeed>;
  /** Downloads the book (an EPUB, else a PDF) of the page `feedUrl` into the library. */
  opdsAdd(sourceId: string, feedUrl: string, entryId: string): Promise<Novel>;

  // Project Gutenberg (built in; requests are paced to one every two seconds, so a page can take a moment).
  gutenbergList(query: string | null, cursor: string | null): Promise<NovelGutenbergPage>;
  gutenbergDetails(number: string): Promise<NovelPublication>;
  gutenbergAdd(number: string): Promise<Novel>;

  // Book search and metadata. Requests go from the core with a generic `Yorin (https://yorin.app)` User-Agent.
  /** Open Library, Google Books and AniList light novels merged; `failed` names the catalogues that did not answer. */
  bookSearch(query: string): Promise<NovelBookResults>;
  /** A Discover row: `anilist` (trending light novels) or `openlibrary` (trending today). */
  bookDiscover(row: 'anilist' | 'openlibrary'): Promise<NovelBook[]>;
  /** Gutenberg, every OPDS server and every installed plugin: where "Find a copy" can look. */
  copyPlaces(): Promise<NovelCopyPlace[]>;
  /** One place's results that are `book` (a search by its title, filtered by title and author). */
  findCopy(place: NovelCopyPlace, book: NovelBook): Promise<NovelCopy[]>;
  /** Saves the book's ids on the novel added from a copy (and tags it a light novel when AniList says so). */
  attachBook(novelId: number, book: NovelBook): Promise<void>;

  // Details from catalogs (title page). Open Library + Google Books for books, AniList for light and web novels.
  /** Cached details; when nothing was ever linked, a good match is linked automatically (one search per catalog). */
  details(novelId: number): Promise<NovelDetailsView>;
  /** Fetches again (stale cache, or retry after an error); never changes a manual link. */
  detailsRefresh(novelId: number): Promise<NovelDetailsView>;
  /** "Change match": search by `query`; the likeliest first. */
  detailsSearch(novelId: number, query: string): Promise<NovelDetailsResults>;
  /** Links by hand (never overridden by auto-match). */
  detailsLink(novelId: number, catalog: string, id: string): Promise<NovelDetailsView>;
  /** Sources whose "Covers" setting is "Catalog first" (local; every other source is on "Source"). */
  coverModes(): Promise<string[]>;
  setCoverMode(sourceId: string, catalogFirst: boolean): Promise<void>;
  /** The matched catalog cover (image route url) of a novel of a "Catalog first" source, else null. One lookup, remembered. */
  catalogCover(novelId: number): Promise<string | null>;
  /** Unlinks and forgets the cache; the page does not auto-match again. */
  detailsUnlink(novelId: number): Promise<NovelDetailsView>;

  /** Called when the core changed anything Novels shows (library, chapters, progress, repos). Returns the unsubscribe. */
  onChanged(listener: () => void): Promise<() => void>;
}

// Trackers (AniList `format: NOVEL`, MyAnimeList `light_novel` / `novel`). Novels use the shared tracking commands
// (`src/lib/tracking`: `track_get`, `track_search`, `track_bind`, `track_update`, `track_unbind`, `track_pull`,
// `track_catch_up`, `track_undo`) with owner `'novel'` and the kind `'novel'` for `track_search`; links live in
// `novel_track`. Chapters read move the tracker forward only, as for manga. "Import from trackers"
// (`tracker_import_preview` / `tracker_import_run`) lists novels as items of kind `'novel'` and adds the ones not in the
// library as entries without a source (source key `novel/tracker`, url `<anilist|mal|hardcover>:<id>`), in the status
// category they have on the tracker; the user matches one to a plugin from its page. Hardcover (a pasted API token,
// books only) is the first tracker of a book's sheet; its progress is chapters converted through the edition's pages.

/** What a sign-in failure's message starts with (`opds.rs`'s `AUTH_PREFIX`). */
export const OPDS_AUTH_PREFIX = 'Sign-in needed';

/** The built-in source id of Project Gutenberg's books is `md5("novel/gutenberg")`; its page is `/sources/novel/gutenberg`. */
export const GUTENBERG_ROUTE = '/sources/novel/gutenberg';

/** `md5("novel/gutenberg")` as the string a `Novel.sourceId` carries (`yorin_novel::ids::gutenberg_source_id`). */
export const GUTENBERG_SOURCE_ID = '750274390528843723';

/** The `owner` the tracking commands take for a novel. */
export const NOVEL_TRACK_OWNER = 'novel';
/** The `kind` `track_search` takes for novels. */
export const NOVEL_TRACK_KIND = 'novel';

/** A host a plugin requested, with its "Load through browser" switch. */
export interface NovelBrowserHost {
  host: string;
  enabled: boolean;
}
