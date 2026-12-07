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
| Novel / EPUB reader | – | ❌ | ⚠️ EPUB through the manga reader | ❌ | ➖ | Planned in task "Plan Novels" |

## Browse, sources and migration

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Extension repos, install | `manga-host` | ✅ `App/Browse/ExtensionsView.swift` | ✅ `…/ui/browse/extension`, `mihon/feature/jssources` | ✅ `repos_list`, `extension_install` | ➖ | |
| Popular / latest / search / filters | – | ✅ `App/Browse/BrowseSourceView.swift` | ✅ `…/ui/browse/source` | ✅ `src/routes/(app)/sources/[id]` | ➖ | |
| Global search, search history | – | ✅ `App/Browse/GlobalSearchView.swift` | ✅ `…/ui/search` | ✅ `src/routes/(app)/search` | ➖ | |
| Suwayomi server sources | `suwayomi` | ✅ `App/Browse/Suwayomi` | ✅ `mihon/feature/suwayomi` | ✅ `crates/yorin-suwayomi` | ➖ | |
| Source health, manage sources | – | ✅ `App/Browse/SourceHealthView.swift` | ✅ `mihon/feature/sourcehealth` | ❌ | ➖ | Task "Desktop: library extras" (paused) |
| Local files (folders, CBZ) | – | ✅ `App/Local` | ✅ `source-local` | ✅ `src-tauri/src/manga/local.rs` (+ drag and drop) | ➖ | |
| Source migration (single and batch) | – | ✅ `App/Browse/MigrationViews.swift`, `BatchMigration.swift` | ✅ `mihon/feature/migration` | ❌ | ➖ | Task "Desktop: source migration" |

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
| Anime scrobbling, retry queue | – | ✅ `App/MediaTracking/TV/TVScrobbleHooks.swift` | ✅ `mihon/feature/media/tracking` | ✅ `track_retry` | ➖ | |

## Backup and sync

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| `.tachibk` backup and restore, automatic backups | `backup` | ✅ `Packages/MangaKit/…/Backup` | ✅ `…/data/backup` | ✅ `crates/yorin-backup`, `src-tauri/src/backups.rs` | ➖ | |
| Folder sync ("Shiori Sync" folder) | `sync` | ✅ `App/Sync` | ❌ | ✅ `src-tauri/src/sync.rs` | ➖ | Task "Android: folder sync" (DESKTOP_PLAN D14) |
| Yorin account: QR sign-in, devices (both builds) | – | ✅ `App/Account` | ✅ `mihon/feature/account` | ✅ `src/lib/account` | ➖ | |
| Account sync (Yorin account) | `sync/merge-cases.json` | ✅ `App/Account/AccountController.swift` | ✅ `feature-account/…/SyncEngine.kt` | ✅ `src-tauri/src/account.rs` | ➖ | |
| Continue on another device (handoff hint) | – | ✅ `App/Sync/Continuity.swift` (Handoff) | ❌ | ✅ `sync_hint` | ➖ | Covered by the folder-sync task on Android |
| Device transfer / send to TV | – | ✅ `App/Settings/SendToTVView.swift` | ✅ `mihon/feature/transfer` | ➖ | ➖ | Not planned on desktop |

## Media (anime, shows, movies)

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Discover (AniList, TMDB), schedule, onboarding | `anilist-seasons` | ✅ `App/Media/Discover` | ✅ `mihon/feature/media/discover` | ✅ `src/routes/(app)/discover`, `tracking/discover.rs` | ➖ | Desktop asks for its own TMDB key |
| Show page, seasons, episodes | `anime-match`, `anizip` | ✅ `App/MediaShow`, `App/Media/SeasonPicker.swift` | ✅ `mihon/feature/media/ui/detail` | ✅ `src/lib/media/MediaTitle.svelte` | ➖ | |
| Media library, continue watching, updates | – | ✅ `App/Media/MediaLibraryView.swift` | ✅ `mihon/feature/media/ui/library` | ✅ `src/lib/media/library.svelte.ts` | ➖ | |
| Media extensions (repos) | `media-host` | ✅ `App/Media/MediaExtensionsView.swift` | ✅ `mihon/feature/media/aniyomi` | ✅ `media_repo_add` | ➖ | |
| Stremio add-ons | `stremio` | ✅ `App/Media/Stremio` | ✅ `mihon/feature/media/stremio` | ✅ `crates/yorin-stremio` | ➖ | |
| Nuvio plugins | `nuvio` | ✅ `App/Media/Nuvio` | ✅ `mihon/feature/media/nuvio` | ✅ `crates/yorin-nuvio` | ➖ | |
| Jellyfin / Emby servers | `jellyfin` | ✅ `App/Media/Jellyfin` | ✅ `mihon/feature/media/jellyfin` | ✅ `crates/yorin-jellyfin` | ➖ | |
| Network shares (WebDAV, SMB) | `webdav` | ✅ WebDAV + SMB `App/Media/Shares` | ✅ `mihon/feature/media/shares` (WebDAV fixture test, SMB) | ⚠️ WebDAV only `crates/yorin-shares` | ➖ | SMB on desktop: OS mounts cover it; not planned |
| TorBox | `torbox` | ✅ `App/Media/TorBox` | ✅ `mihon/feature/media/torbox` | ✅ `crates/yorin-torbox` | ➖ | |
| Torrent streaming (opt-in) | – | ✅ `App/Media/Torrent` | ✅ `torrent-core` | ✅ `crates/yorin-torrent` (VPN check) | ➖ | |
| Stream ranking | `logic-cases.json` → `ranker` | ✅ reference | ⚠️ extra plugin and binge-group keys | ⚠️ remembered label above Sub/Dub, no multi-audio or raw handling | ➖ | Task "Stream ranking parity" (existing) |

## Player

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Engine | – | AVPlayer + MPV | ExoPlayer | libmpv (hls.js fallback) | ➖ | Different by design |
| Subtitles: tracks, files, OpenSubtitles, SubtitleCat, styling, languages | `subtitles`, `opensubtitles` | ✅ `App/Player/PlayerModel+SubtitleSources.swift` | ✅ `mihon/feature/media/core` | ✅ `src/lib/player` | ➖ | |
| Sub / dub switching | – | ✅ `App/Player/PlayerModel+SubDub.swift` | ✅ `SubDubChoice.kt` | ✅ `TracksPanel.svelte` | ➖ | |
| Skip intro / outro (AniSkip) | `aniskip` | ✅ `App/Player/PlayerSettings.swift` | ✅ `AniSkipClient.kt` | ✅ `media/commands.rs` | ➖ | |
| Auto next episode, resume position | – | ✅ `App/Player/PlayerModel+Binge.swift` | ✅ | ✅ `src/lib/player/play-memory.ts` | ➖ | |
| Sleep timer | – | ✅ `App/Player/SleepTimer.swift` | ✅ `SleepTimer.kt` | ➖ | ➖ | Not planned on desktop |
| Picture in picture | – | ✅ `PlayerVideoSurface.swift` | ✅ `PlayerActivity.kt` | ⚠️ pop-out always-on-top window | ➖ | Accepted difference |
| AirPlay / Chromecast | – | ✅ AirPlay | ➖ | ➖ | ➖ | No Chromecast anywhere; not planned |
| Gestures, audio boost | – | ✅ | ✅ `PlayerGestures.kt` | ➖ | ➖ | |
| Audio output device, media keys, stats overlay | – | ➖ | ➖ | ✅ `player.rs`, `media_keys.rs` | ➖ | Desktop-only |

## Settings and app

| Feature | Contract | iOS | Android | Desktop | Web | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Themes, appearance, settings search | – | ✅ `App/Theme`, `App/Settings/SettingsView.swift` | ✅ `SettingsAppearanceScreen.kt` | ✅ `src/lib/settings` | ➖ | |
| App lock (PIN, biometrics) | – | ✅ `App/Shell/Security.swift` | ✅ `SettingsSecurityScreen.kt` | ➖ | ➖ | Desktop relies on the OS session lock |
| Onboarding, What's new, self-updater | – | ✅ `App/Onboarding`, `App/Updater` | ✅ `mihon/feature/whatsnew`, `…/data/updater` | ✅ `src/routes/welcome`, `tauri_plugin_updater` | ➖ | |
| Notifications, reminders | – | ✅ `App/Library/UpdateNotifications.swift` | ✅ `…/data/notification` | ✅ `src-tauri/src/notify.rs`, `jobs.rs` | ➖ | |

## Platform-only

| Feature | iOS | Android | Desktop | Notes |
| --- | --- | --- | --- | --- |
| Home-screen widgets | ➖ | ✅ `presentation-widget` | ➖ | Not planned on iOS |
| Shortcuts / App Intents / quick actions | ✅ `App/Shell/AppIntents.swift` | ✅ app shortcuts in `MainActivity.kt` | ➖ | |
| Spotlight, Handoff | ✅ `App/Sync/SpotlightIndexer.swift` | ➖ | ➖ | |
| TV app | ➖ (send to TV) | ✅ `mihon/feature/tv` | ➖ | |
| Tray, single instance, window state, command palette, drag and drop | ➖ | ➖ | ✅ `src-tauri/src/tray.rs`, `src/lib/shell/CommandPalette.svelte` | |
| Deep links (`yorin://`, `tachiyomi://`) | ✅ `App/Shell/DeepLinks.swift` | ✅ `…/ui/deeplink` | ✅ `src-tauri/src/lib.rs` | |

## Notes from the audit

- Android's `shiori.social` Gradle property defaults to `true` when absent (`apps/android/app/build.gradle.kts`), so
  a bare `./gradlew assembleRelease` builds the Friends flavor. Release builds go through `scripts/build-shiori.sh`,
  which always passes the flag, so shipped APKs are correct.
- Not yet checked by hand: whether every Android media provider and the WebGPU reader viewer are reachable from the
  UI.
