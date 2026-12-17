# Feature parity

Which app has what. A user-facing feature lands on every app where it makes sense, or its gap is listed here with a
task for each missing app (`docs/PLATFORM_ARCHITECTURE.md` §7 has the original template). The
public list on yorin.app, `apps/web/src/lib/features.ts`, is written from this file: a change here that a user would
notice updates it in the same piece of work (plain language, plain builds only).

Status: ✅ shipped · 🚧 in progress · 📅 planned · ⚠️ differs between apps · ❌ missing · ➖ not applicable.

First full audit: 2026-12-07, from file and command inventories of each app (names and entry points, not a click-through
of every screen). Paths: iOS relative to `apps/ios`, Android to `apps/android/app/src/main/java`, desktop to
`apps/desktop`. A row with ❌ names its NEXUS task in Notes. Friends (social-build) features are not tracked here; their gaps
are planned only in Friends-build work.

## Library and history

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Library with categories, sort, filters | `backup` | ✅ `App/Library/LibraryView.swift` | ✅ `…/ui/library/LibraryTab.kt` | ✅ `src/lib/manga/MangaLibrary.svelte` | ➖ | |
| Smart categories / shelves | – | ✅ `App/Library/SmartCategories.swift` | ✅ `mihon/feature/shelves/SmartShelves.kt` | ✅ `src/lib/manga/SmartCategoryEditor.svelte` | ➖ | |
| Library update check, schedule, notifications | – | ✅ `App/Library/LibraryUpdater.swift` | ✅ (from Mihon) | ✅ `src-tauri/src/manga/commands.rs` | ➖ | |
| Update preview before applying | – | ✅ `App/Library/LibraryUpdatePreviewView.swift` | ✅ `mihon/feature/updatepreview` | ❌ | ➖ | Task "Desktop: library extras" (paused) |
| Updates feed | – | ✅ | ✅ `…/ui/updates` | ✅ `src/routes/(app)/updates` | ➖ | |
| History / recents | `backup` | ✅ `App/Recents/RecentsView.swift` | ✅ `…/ui/history` | ✅ `src/routes/(app)/history` | ➖ | |
| Title aliases (English / romaji) | – | ✅ `App/Library/TitleAliases.swift` | ✅ `mihon/feature/titles` | ✅ `src-tauri/src/tracking/titles.rs` | ➖ | |
| Release rhythm, upcoming, binge queue, personal top lists | – | ✅ `App/Library/ReleaseRhythmViews.swift`, `App/Personal` | ✅ `mihon/feature/rhythm`, `upcoming`, `queue`, `ratings` | ❌ | ➖ | Task "Desktop: library extras" (paused) |
| Recommendations / more like this | – | ✅ `App/Manga/Recommendations.swift` | ✅ `mihon/feature/recommendations` | ⚠️ media only (`media_similar`) | ➖ | Task "Desktop: library extras" (paused) |
| Duplicate detection, surprise me, library insights | – | ✅ `App/Library/DuplicateMangaDialog.swift` | ⚠️ duplicates only (`…/presentation/manga/DuplicateMangaDialog.kt`) | ❌ | ➖ | Task "Desktop: library extras" (paused) |
| Edit title, custom covers, scanlator filter | `backup` | ✅ `App/Manga/EditMangaSheet.swift` | ✅ (from Mihon) | ❌ | ➖ | Task "Desktop: library extras" (paused) |
| Stats, reading habits, streaks, year in review | – | ✅ `App/Settings/StatsView.swift`, `App/Habits` | ✅ `…/ui/stats`, `mihon/feature/habits` | ❌ | ➖ | Task "Desktop: stats, habits and recaps" |
| Recaps (shareable cards) | – | ✅ `App/Recaps` | ✅ `mihon/feature/recaps` | ❌ | ➖ | Task "Desktop: stats, habits and recaps" |

## Manga reader

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Paged and webtoon modes, direction, fit | – | ✅ `App/Reader/ReaderViewers.swift` | ✅ `…/ui/reader/viewer` | ✅ `src/lib/reader` | ➖ | |
| Double-page spreads | – | ✅ `App/Reader/ReaderSpreads.swift` | ✅ `DualPageSettings.kt` | ✅ `src/lib/reader/spreads.ts` | ➖ | |
| Zoom, colour filters | – | ✅ | ✅ | ✅ `src/lib/reader/prefs.ts` | ➖ | |
| Auto-scroll | – | ✅ `App/Reader/ReaderAutoScroll.swift` | ✅ `mihon/feature/autoscroll` | ✅ `prefs.ts` | ➖ | |
| Page bookmarks | `backup` | ✅ `App/Reader/ReaderPageBookmarks.swift` | ✅ `mihon/feature/pagebookmarks` | ✅ `reader_set_bookmarks` | ➖ | |
| Page enhance | – | ✅ `App/Reader/PageEnhance.swift` | ✅ `mihon/feature/enhance` | ➖ | ➖ | Not planned on desktop |
| Reading pace / time left | – | ✅ `App/Reader/ReadingPace.swift` | ✅ `mihon/feature/readingpace` | ➖ | ➖ | Not planned on desktop |
| Panel detection, live text, sleep timer | – | ✅ `App/Reader/PanelReading.swift` | ❌ | ➖ | ➖ | iOS-only for now; port to Android only on request |
| Keyboard shortcuts | – | ✅ `App/Reader/ReaderKeyboard.swift` | ✅ (from Mihon) | ✅ `src/lib/reader/ShortcutsOverlay.svelte` | ➖ | |
| Incognito mode | – | ✅ `App/Settings/MoreSettingsViews.swift` | ✅ `SecurityPreferences.kt` | ✅ `src/lib/settings/schema.ts` | ➖ | |

## Browse, sources and migration

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Extension repos, install | `manga-host` | ✅ `App/Browse/ExtensionsView.swift` | ✅ `…/ui/browse/extension`, `mihon/feature/jssources` | ✅ `repos_list`, `extension_install` | ➖ | iOS also runs Mihon extensions on the iPhone (beta, 0.22.24): `App/LocalExtensions`, Settings › Sources › Manga › On this iPhone; CloudStream extensions too, through Yorin Server's engine in the same runtime (paired as "This iPhone"). Desktop runs them through its built-in Yorin Server. |
| Popular / latest / search / filters | – | ✅ `App/Browse/BrowseSourceView.swift` | ✅ `…/ui/browse/source` | ✅ `src/routes/(app)/sources/[id]` | ➖ | |
| Global search, search history | – | ✅ `App/Browse/GlobalSearchView.swift` | ✅ `…/ui/search` | ✅ `src/routes/(app)/search` | ➖ | |
| Suwayomi server sources | `suwayomi` | ✅ `App/Browse/Suwayomi` | ✅ `mihon/feature/suwayomi` | ✅ `crates/yorin-suwayomi` | ➖ | |
| Source health, manage sources | – | ✅ `App/Browse/SourceHealthView.swift` | ✅ `mihon/feature/sourcehealth` | ❌ | ➖ | Task "Desktop: library extras" (paused) |
| Manage sources: installed sources grouped by repository, big groups collapsed | – | ✅ `App/Browse/ManageSources.swift` | ✅ `mihon/feature/managesources` (phone and TV) | ❌ `src/lib/sources/manage.ts` lists them flat | ➖ | Desktop gap, no task yet |
| Browse as the source list, Settings › Sources (a section per type, a page per repository, Install all, sibling indexes of a repository) | – | ✅ `App/Browse`, `App/Settings` (design `docs/design/browse-sources`) | ✅ `mihon/feature/managesources`, `…/ui/browse` | ❌ `src/routes/(app)/sources` keeps its own layout | ➖ | Desktop gap, no task yet |
| Local files (folders, CBZ) | – | ✅ `App/Local` | ✅ `source-local` | ✅ `src-tauri/src/manga/local.rs` (+ drag and drop) | ➖ | |
| Source migration (single and batch) | – | ✅ `App/Browse/MigrationViews.swift`, `BatchMigration.swift` | ✅ `mihon/feature/migration` | ✅ `src/lib/migrate`, `manga_migrate` | ➖ | Desktop: no pinned/hidden sources or language filter in the picker, no custom covers |

## Downloads

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Manga download queue, auto-download, cleanup | – | ✅ `App/Downloads` | ✅ `…/data/download`, `mihon/feature/cleanup` | ✅ `src/routes/(app)/downloads`, `prefs.rs` | ➖ | |
| Media downloads (episodes, movies, offline play) | – | ✅ `App/MediaDownloads` | ✅ `mihon/feature/media/download` | ✅ `src/lib/media/download-flow.svelte.ts` | ➖ | |

## Trackers

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| AniList, MyAnimeList, Kitsu, MangaUpdates | – | ✅ `App/Tracking` | ✅ `…/data/track` | ✅ `crates/yorin-track` | ➖ | |
| Trakt, Simkl (TV and movies) | – | ✅ `App/MediaTracking/TV` | ✅ `…/data/track`, `mihon/feature/media/tracking/tv` | ✅ `crates/yorin-track` | ➖ | |
| Bangumi, Comick, Hikka, Kavita, Komga, MangaBaka, Shikimori | – | ➖ | ✅ (mostly from Mihon) | ➖ | ➖ | Android-only by decision |
| Import library from a tracker | – | ✅ `App/Tracking/TrackerImportView.swift` | ✅ `mihon/feature/trackerimport` | ✅ `src-tauri/src/tracking/import.rs` | ➖ | |
| Import from Stremio (library, progress, add-ons) | `stremio-import` | 🚧 `App/StremioImport` | 🚧 `mihon/feature/media/stremio/importer` | 🚧 `src-tauri/src/media/stremio_import.rs` | ➖ | Plan `docs/stremio-import.md`; built on iOS and desktop, Android in progress; not released |
| Anime scrobbling, retry queue | – | ✅ `App/MediaTracking/TV/TVScrobbleHooks.swift` | ✅ `mihon/feature/media/tracking` | ✅ `track_retry` | ➖ | |

## Backup and sync

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| `.tachibk` backup and restore, automatic backups | `backup` | ✅ `Packages/MangaKit/…/Backup` | ✅ `…/data/backup` | ✅ `crates/yorin-backup`, `src-tauri/src/backups.rs` | ➖ | |
| Manga source repos in backups (`ShioriExtras` 7; restore adds the missing ones) | `backup/manga_repos_*` | ✅ JS repos and Aidoku lists (`App/Settings/MangaRepoBackup.swift`) | ✅ JS repos (`data/backup/MangaRepoBackup.kt`; APK repos stay in Mihon's 106) | ✅ `desktop_repo` (`crates/yorin-backup/src/manga_repos.rs`) | ➖ | Android skips Aidoku lists (it can't run them) |
| Restore a Paperback backup (`.pas4`: library, categories, chapters, progress; Sources to connect) | – | ✅ iOS 0.22.19 (`App/Settings/PaperbackRestoreView.swift`) | ❌ | ❌ | ➖ | Android and desktop gap, no task yet |
| Folder sync ("Shiori Sync" folder) | `folder-sync` | ✅ `App/Sync` | ✅ `feature-sync`, `app/.../mihon/feature/foldersync` (Settings › Data and storage › Folder sync) | ✅ `src-tauri/src/sync.rs` | ➖ | `docs/ANDROID_FOLDER_SYNC.md` |
| Yorin account: QR sign-in, devices (both builds) | – | ✅ `App/Account` | ✅ `mihon/feature/account` | ✅ `src/lib/account` | ➖ | |
| Account sync (Yorin account) | `sync/merge-cases.json` | ✅ `App/Account/AccountController.swift` | ✅ `feature-account/…/SyncEngine.kt` | ✅ `src-tauri/src/account.rs` | ➖ | |
| Set up from your account (a new device gets your repositories, sources, add-ons, servers and plugins; skip any row per device) | – | ✅ | ✅ (phone and TV) | ✅ | ➖ | `docs/setup-sync.md`; listed on yorin.app/features |
| Continue on another device (handoff hint) | – | ✅ `App/Sync/Continuity.swift` (Handoff) | ✅ `mihon/feature/foldersync/ContinueElsewhere.kt` (manga and title pages) | ✅ `sync_hint` | ➖ | Android's TV title page has no hint yet |
| Continue on (live: what plays or is read on your other devices, one tap resumes) | `continueOn` in `logic-cases.json` | ✅ `App/Account/ContinueOn` | ✅ `mihon/feature/account/continueon` (phone and TV) | ✅ `src-tauri/src/continue_on.rs`, `src/lib/continueOn` | ➖ | `docs/continue-on.md`; needs the `now_playing` migration live |
| Device transfer / send to TV | – | ✅ `App/Settings/SendToTVView.swift` | ✅ `mihon/feature/transfer` | ➖ | ➖ | Not planned on desktop |

## Media (anime, shows, movies)

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Discover (AniList, TMDB), schedule, onboarding | `anilist-seasons` | ✅ `App/Media/Discover` | ✅ `mihon/feature/media/discover` | ✅ `src/routes/(app)/discover`, `tracking/discover.rs` | ➖ | Desktop asks for its own TMDB key |
| Show page, seasons, episodes | `anime-match`, `anizip` | ✅ `App/MediaShow`, `App/Media/SeasonPicker.swift` | ✅ `mihon/feature/media/ui/detail` | ✅ `src/lib/media/MediaTitle.svelte` | ➖ | |
| Media library, continue watching, updates | – | ✅ `App/Media/MediaLibraryView.swift` | ✅ `mihon/feature/media/ui/library` | ✅ `src/lib/media/library.svelte.ts` | ➖ | |
| Media library Display: layouts, items per row, badges, category layout, per mode | – | ✅ `App/Media/MediaLibraryDisplayPrefs.swift`, `MediaCore/MediaLibraryDisplay.swift` | ✅ `mihon/feature/media/ui/library` | ✅ | ➖ | Design: `docs/design/media-library-display/` |
| Clear all media history (Anime, Movies & TV) | – | ❌ removes per title only | ✅ Recents › Clear history (watched marks and progress stay) | ➖ | ➖ | No task yet |
| Remove one title from media history | – | ✅ | ❌ | ➖ | ➖ | No task yet |
| Media extensions (repos) | `media-host` | ✅ `App/Media/MediaExtensionsView.swift` | ✅ `mihon/feature/media/aniyomi` | ✅ `media_repo_add` | ➖ | |
| Stremio add-ons | `stremio` | ✅ `App/Media/Stremio` | ✅ `mihon/feature/media/stremio` | ✅ `crates/yorin-stremio` | ➖ | |
| Nuvio plugins | `nuvio` | ✅ `App/Media/Nuvio` | ✅ `mihon/feature/media/nuvio` | ✅ `crates/yorin-nuvio` | ➖ | |
| Jellyfin / Emby servers | `jellyfin` | ✅ `App/Media/Jellyfin` | ✅ `mihon/feature/media/jellyfin` | ✅ `crates/yorin-jellyfin` | ➖ | |
| Network shares (WebDAV, SMB) | `webdav` | ✅ WebDAV + SMB `App/Media/Shares` | ✅ `mihon/feature/media/shares` (WebDAV fixture test, SMB) | ⚠️ WebDAV only `crates/yorin-shares` | ➖ | SMB on desktop: OS mounts cover it; not planned |
| TorBox | `torbox` | ✅ `App/Media/TorBox` | ✅ `mihon/feature/media/torbox` | ✅ `crates/yorin-torbox` | ➖ | |
| Torrent streaming (opt-in) | – | ✅ `App/Media/Torrent` | ✅ `torrent-core` | ✅ `crates/yorin-torrent` (VPN check) | ➖ | |
| Stream ranking | `logic-cases.json` → `ranker` (9 cases) | ✅ reference | ✅ (plus plugin-last and binge-group keys, neutral when streams carry neither) | ✅ `ranker.rs` + `sub_dub.rs` | ➖ | Plugin streams and binge groups are ordered outside the shared ranker (decision 2026-12-07) |

## Books

Web novels (LNReader plugins), light novels and books (EPUB, PDF, OPDS, Project Gutenberg); plan in
`docs/NOVELS_PLAN.md`. Android TV has no Books mode (➖ for TV). The shared runtime and reader are
`shared/novel-runtime` and `shared/novel-reader`.

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Books mode: library, title page, recents, search | `novels/ids.json` | ✅ `App/Novels` | ✅ `mihon/feature/novels/ui` | ✅ `src/lib/novels` | ➖ | Off by default (switch in Settings). TV ➖ |
| LNReader plugin repos, browse, filters, global search | `novels/plugins` | ✅ `Packages/MangaKit/Sources/NovelRuntime` | ✅ `mihon/feature/novels/runtime` | ✅ `crates/yorin-novel` | ➖ | Example plugins only in tests |
| Reader (paged/scroll, themes, fonts, position restore) | `novels/blocks`, `novels/locator` | ✅ `App/Novels/NovelReaderView.swift` | ✅ `mihon/feature/novels/reader` | ✅ `src/lib/novels/NovelReader.svelte` | ➖ | Shared web reader `shared/novel-reader` |
| Reader customisation (text, page, columns, colours, profiles, custom fonts, status line, auto-scroll) | `novels/reader/settings-cases.json` | ✅ `App/Novels/NovelReaderSettingsSheet.swift` | ✅ `mihon/feature/novels/reader/NovelReaderSettingsSheet.kt` | ✅ `src/lib/novels/ReaderSettingsPanel.svelte` | ➖ | Battery, volume keys, keep awake: phones only |
| Read aloud (sentence highlight, next chapter) | – | ✅ `App/Novels/NovelSpeaker.swift` | ✅ `mihon/feature/novels/reader/NovelSpeaker.kt` | ✅ web speech in the reader | ➖ | |
| Plugin book files (any format, `resolveBookFile`, Download & read) | `novels/bookfiles`, `novels/plugins/example` | ✅ `Packages/MangaKit/Sources/NovelRuntime/NovelBookFileDownloader.swift` | ✅ `mihon/feature/novels/runtime/NovelBookFileDownloader.kt` | ✅ `src-tauri/src/novels/bookfiles.rs` | ➖ | EPUB/PDF read in Yorin; other formats open in another app |
| Plugin settings (`pluginSettings`) | `novels/plugins/example/expected-settings.json` | ✅ `App/Novels/NovelPluginSettingsSheet.swift` | ✅ `mihon/feature/novels/ui/NovelPluginSettingsScreen.kt` | ✅ `src/lib/novels/NovelSettingsSheet.svelte` | ➖ | |
| Browser checks and browser mode per site | – | ✅ `App/Novels/WebViewNovelBrowser.swift` | ✅ `mihon/feature/novels/runtime/NovelBrowserFetcher.kt` | ✅ `src-tauri/src/novels/browser.rs` | ➖ | |
| EPUB import | `novels/epub` | ✅ `App/Novels/NovelImporter.swift` | ✅ `mihon/feature/novels/NovelImporter.kt` | ✅ `crates/yorin-novel/src/epub.rs` | ➖ | |
| PDF books | – | ✅ `App/Novels/NovelPDFReader.swift` | ✅ `mihon/feature/novels/reader/NovelPdfReader.kt` | ✅ `src/lib/novels/PdfView.svelte` | ➖ | |
| OPDS book servers (Calibre-Web, Kavita, Komga, Standard Ebooks) | `novels/opds` | ✅ `App/Novels/Books` | ✅ `mihon/feature/novels/opds` | ✅ `src/lib/novels/OpdsBrowse.svelte` | ➖ | |
| Project Gutenberg | – | ✅ `Packages/MangaKit/Sources/NovelCore/Gutenberg.swift` | ✅ `mihon/feature/novels/opds/Gutenberg.kt` | ✅ `crates/yorin-novel/src/gutenberg.rs` | ➖ | |
| Book search, Find a copy, Discover rows | – | ✅ `App/Novels/Books/BookFindCopy.swift` | ✅ `mihon/feature/novels/books` | ✅ `src/lib/novels/BookSheet.svelte` | ➖ | |
| Library updates, chapter downloads | – | ✅ `App/Novels/NovelRefresher.swift` | ✅ `mihon/feature/novels/update` | ✅ `src-tauri/src/novels` | ➖ | |
| AniList / MyAnimeList novel tracking and import | – | ✅ `App/Novels/NovelTrackingManager.swift` | ✅ `mihon/feature/novels/tracking` | ✅ `crates/yorin-track` | ➖ | |
| Hardcover tracker (books) | – | ✅ `App/Tracking/HardcoverTracker.swift` | ✅ `eu/kanade/tachiyomi/data/track/hardcover` | ✅ `crates/yorin-track/src/hardcover.rs` | ➖ | Personal token for now |
| Books in backups (7701–7703, reader settings) | `backup/novels_small` | ✅ | ✅ | ✅ | ➖ | |
| Books in account sync | `sync/novel-merge-cases.json` | ✅ | ✅ | ✅ | ➖ | Server migration `novel` kind to deploy |
| Books in folder sync | `docs/media-sync.md` | ✅ | ✅ `yorin/sync/NovelModel.kt` (`:feature-sync`) | ✅ | ➖ | |

## Player

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Engine | – | AVPlayer + MPV | ExoPlayer | libmpv (hls.js fallback) | ➖ | Different by design |
| Subtitles: tracks, files, OpenSubtitles, SubtitleCat, styling, languages | `subtitles`, `opensubtitles` | ✅ `App/Player/PlayerModel+SubtitleSources.swift` | ✅ `mihon/feature/media/core` | ✅ `src/lib/player` | ➖ | |
| Sub / dub switching | – | ✅ `App/Player/PlayerModel+SubDub.swift` | ✅ `SubDubChoice.kt` | ✅ `TracksPanel.svelte` | ➖ | |
| Skip intro / outro (AniSkip) | `aniskip` | ✅ `App/Player/PlayerSettings.swift` | ✅ `AniSkipClient.kt` | ✅ `media/commands.rs` | ➖ | |
| Auto next episode, resume position | – | ✅ `App/Player/PlayerModel+Binge.swift` | ✅ | ✅ `src/lib/player/play-memory.ts` | ➖ | |
| Start in full screen (skip the watch page) | – | ✅ `App/Player/PlayerFullScreenPolicy.swift` | ✅ `ui/player/PlayerPreferences.kt` | ✅ opens full window already | ➖ | Off by default on phones; hidden on TV |
| Sleep timer | – | ✅ `App/Player/SleepTimer.swift` | ✅ `SleepTimer.kt` | ➖ | ➖ | Not planned on desktop |
| Picture in picture | – | ✅ `PlayerVideoSurface.swift` | ✅ `PlayerActivity.kt` | ⚠️ pop-out always-on-top window | ➖ | Accepted difference |
| AirPlay / Chromecast | – | ✅ AirPlay | ➖ | ➖ | ➖ | No Chromecast anywhere; not planned |
| Gestures, audio boost | – | ✅ | ✅ `PlayerGestures.kt` | ➖ | ➖ | |
| Audio output device, media keys, stats overlay | – | ➖ | ➖ | ✅ `player.rs`, `media_keys.rs` | ➖ | Desktop-only |

## Settings and app

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Themes, appearance, settings search | – | ✅ `App/Theme`, `App/Settings/SettingsView.swift` | ✅ `SettingsAppearanceScreen.kt` | ✅ `src/lib/settings` | ➖ | |
| Customizable title pages (bar style, icon colour, bar and ⋯ buttons, Share at the top right, other title) | – | ✅ `App/Settings/TitlePageSettings.swift`, `App/Shell/TitleBar.swift` | ✅ `mihon/feature/titlepage/` (`TitlePageLayout.kt`, `TitleBar.kt`, `TitlePageEditor.kt`), `MangaToolbar.kt`, `MangaInfoHeader.kt`, `MediaShowPage.kt`, `NovelDetailScreen.kt` | ❌ | ➖ | iOS first (design `docs/design/title-pages`); desktop to follow. Android: phone only (TV ➖), layouts are not synced (Android has no settings sync; they are in the backup with the other preferences) |
| Settings › Modes: one switch per mode (Manga, Anime, Movies & TV, Books) | – | ✅ `App/Settings/SettingsView.swift` | ✅ `…/settings/screen/SettingsMediaScreen.kt` | ❌ | ➖ | Desktop gap, no task yet |
| App lock (PIN, biometrics) | – | ✅ `App/Shell/Security.swift` | ✅ `SettingsSecurityScreen.kt` | ➖ | ➖ | Desktop relies on the OS session lock |
| Onboarding, What's new, self-updater | – | ✅ `App/Onboarding`, `App/Updater` | ✅ `mihon/feature/whatsnew`, `…/data/updater` | ✅ `src/routes/welcome`, `tauri_plugin_updater` | ➖ | |
| Discord presence (what you watch or read on your Discord profile; off by default) | `discordPresence` in `logic-cases.json` | 📅 | 📅 | ✅ `src-tauri/src/presence.rs`, `crates/yorin-presence`, `src/lib/discord` | ➖ | `docs/discord-presence.md`; TV ➖; phones through the Discord Social SDK, runners for the fixture group come with them |
| Contributors page (people who wrote code or gave an idea; refreshed when it opens; Discord credit) | `contracts/contributors.json`, `fixtures/contributors/cases.json` | ✅ `App/Settings/ContributorsView.swift`, `MangaCore/Contributors.swift` | ✅ `mihon/feature/contributors` | ✅ `src/lib/contributors`, `src/lib/settings/Contributors.svelte` | ✅ `apps/web/src/routes/credits` | TV shows no links |
| Notifications, reminders | – | ✅ `App/Library/UpdateNotifications.swift` | ✅ `…/data/notification` | ✅ `src-tauri/src/notify.rs`, `jobs.rs` | ➖ | |

## Platform-only

| Feature | iOS | Android | Desktop | Notes |
| --- | --- | --- | --- | --- |
| Home-screen widgets | ➖ | ✅ `presentation-widget` | ➖ | Not planned on iOS |
| Shortcuts / App Intents / quick actions | ✅ `App/Shell/AppIntents.swift` | ✅ app shortcuts in `MainActivity.kt` | ➖ | |
| Spotlight, Handoff | ✅ `App/Sync/SpotlightIndexer.swift` | ➖ | ➖ | |
| TV app | ✅ Apple TV app `App/TV` (target `YorinTV`, tvOS 17, plain only; see `docs/apple-tv.md`) | ✅ `mihon/feature/tv` | ➖ | Apple TV: not yet in CI or released |
| Tray, single instance, window state, command palette, drag and drop | ➖ | ➖ | ✅ `src-tauri/src/tray.rs`, `src/lib/shell/CommandPalette.svelte` | |
| Deep links (`yorin://`, `tachiyomi://`) | ✅ `App/Shell/DeepLinks.swift` | ✅ `…/ui/deeplink` | ✅ `src-tauri/src/lib.rs` | |

## Notes from the audit

- Android's `shiori.social` Gradle property defaults to `true` when absent (`apps/android/app/build.gradle.kts`), so
  a bare `./gradlew assembleRelease` builds the Friends flavor. Release builds go through `scripts/build-shiori.sh`,
  which always passes the flag, so shipped APKs are correct.
- Not yet checked by hand: whether every Android media provider and the WebGPU reader viewer are reachable from the
  UI.
