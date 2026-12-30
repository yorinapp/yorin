# Flutter parity audit 2 (22 Dec 2026)

Read-only re-check of `apps/flutter` (branch `flutter/rewrite`) against native iOS (`apps/ios`, the spec) and native
Android (`apps/android`, spec for Android-only behaviour). Follows `PARITY_AUDIT.md` (68 gaps) after the eight port
batches (anime/CloudStream, novels, robustness, safe update, Android platform, player, shell/settings, Friends) and the
migration Select-sources screen. Nothing was changed in code, nothing was run on a device.

## How it was done

- Every `PARITY_AUDIT.md` row re-checked in the Flutter code (file existence, setting keys, manifest, channel code).
- String sweep: about 6,000 iOS literals (`Text`, `Button`, `Toggle`, `Section`, `Picker`, alerts, ...) looked up in
  `lib/**/*.dart` and `lib/l10n/**/*.arb`. 98 of them are not found (half are tvOS, which stays native, or
  previews/placeholders); the real ones are in the rows below.
- Type sweep: iOS view/sheet/store type names (outside tvOS and Friends) looked up in Dart; the leftovers were
  internal row types or already covered under another name.
- Android: all 252 preference keys of the native `*Preferences.kt` files looked up in `lib/`. 122 have no Flutter key;
  they are not lost (the importer keeps every Android preference as a raw copy, `android_legacy_prefs`,
  `lib/data/importer/legacy_settings_extra.dart:23`) but they do not do anything. Then the manifest, settings screens,
  `mihon/feature/*` packages and the `git log main -150 -- apps/ios apps/android` list.
- Status: done = code found that does what native does; partial = exists but differs or is missing a part; missing =
  nothing found. "check" = the code could not settle it without a click-through.
- Size: S under a day, M a few days, L a week or more. "Blocks" = a user updating in place from the native Nightly
  loses data or a set-up thing (hard), or has a setting reset (soft); "no" = a richer-or-poorer feature only.

## What changed since PARITY_AUDIT.md (headline)

Done since: folder sync format 3 on the native `Shiori Sync/devices/` layout with Android SAF folders; SAF downloads
and local source migration (`lib/data/downloads/saf_migration.dart`); Updates widgets under the native receiver
names; static shortcuts per flavor (`android/app/src/{plain,friends,nightly}/res/xml/shortcuts.xml`); install
permissions, battery row, S Pen actions, foreground download service, iOS background URLSession downloads;
AVPlayer/Media3 engine plus mpv router (`lib/player/video_player_engine.dart`); Android reader options
(`features/reader/reader_android_options.dart`); notification actions and progress notifications; DoH, user agent,
verbose logging, redaction, licences, language picker, debug info, crash log, CSV export; Comick, Novel Updates,
NovelList; iPad sidebar, library split, Android tablet mode; batch migration with source selection and stop dialog;
the Friends 3D card viewer, foil, back renderer, pull reveal, recaps list and detail, profile sections, Core team row.

---

## Library

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Library Settings (layout, badges, category layout and header, English titles, stalled, duplicates, update interval, restrictions, health) | `Settings/LibrarySettingsView.swift:32-169` | `features/settings/library_settings_screen.dart:69-253` | done | - | no |
| Library options sheet, filters, sort, smart categories, shelves, Surprise me, Up next | `Library/LibraryOptionsSheet.swift`, `SmartCategories.swift`, `SurpriseMe.swift` | `features/library/library_options_sheet.dart`, `smart_categories.dart`, `surprise_me.dart`, `library_shelves.dart` | done | - | no |
| iPad sidebar and library split from 1000 pt | `Library/LibrarySplit.swift:7`, `Shell/SidebarShell.swift` | `app/sidebar_shell.dart`, `design/adaptive_layout.dart` | done | - | no |
| Library update preview and rules | `Library/LibraryUpdatePreview*.swift` | `features/library/library_update_menu.dart`, `settings/library_update_categories_screen.dart` | done (check preview screen) | - | no |
| Android grid columns portrait/landscape (`pref_library_columns_*`), random sort + seed, `display_category_tabs`, `categorized_display`, `library_show_updates_count` | `apps/android/.../LibraryPreferences.kt` | none (raw copy only, `legacy_settings_extra.dart:23`) | missing | M | soft: Android users' columns, random sort and tab display reset |
| Android default chapter filter/sort/display defaults (`default_chapter_*`), chapter swipe actions (`pref_chapter_swipe_*`), `pref_update_library_manga_titles` | `LibraryPreferences.kt`, `domain/.../LibraryPreferences` | none | missing | M | soft |
| Android Updates tab filters and `collapse_grouped_updates` (`pref_filter_updates_*`) | `UpdatesPreferences.kt` | `features/recents/recents_options.dart` (iOS shape, no import) | partial | S | soft |
| Mark duplicate read chapters (`mark_duplicate_read_chapter_read`) | `LibraryPreferences.kt` | `data/db/repositories/chapter_repository.dart` (no setting, check) | partial | S | soft |
| Per-mode category editors (Android 133a80191: Novels, Anime and Movies & TV edit their own) | `ui/library/Media*CategoriesScreen.kt` | `features/media_library/media_library_sheets.dart` (iOS-shaped editor), `novels/library/novel_library_screen.dart` | done (check novel editor) | - | no |

## Details (title page)

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Header, chapter rows, flags, swipe, duplicates, custom covers, share card, more like this, reading pace, personal rows, title aliases | `Manga/*`, `Share/ShareCardSheet.swift` | `features/details/*` (manga_header, chapter_row, share_card, more_like_this, reading_pace, personal_details_rows) | done | - | no |
| Title page layout editor ("Customize page", glass capsule option) | `Settings/TitlePageEditor.swift:73,177,226` | `settings/title_pages_screen.dart`, `title_page_layout.dart` | done (wording differs, check) | S | no |
| Per-title Android settings keyed by hash (`pref_media_watch_extension_<hash>`, `pref_media_origin_addon_<hash>`, per-title audio/sub language, source, episode display) | `MediaPreferences.kt` | none: "Watching from" falls back to default (iOS key exists, `ios_import_keys.g.dart`) | missing | M | soft: Android users' per-title choices reset |
| "Choose categories" action on the add-to-library button | `Manga/MangaHeader.swift:167` | (accessibility action only) | n/a | - | no |

## Reader

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Android reader options: landscape zoom, vertical navigator (left, height), reading-mode toast, page pill, hide threshold, e-ink flash (+duration/interval/colour), cutout, webtoon double-tap, skip read/filtered/duplicate, dual-page split + invert, volume keys (+invert), transitions | `ReaderPreferences.kt` | `features/reader/reader_android_options.dart:51-73`, `reader_android_section.dart`, `reader_android_overlays.dart` | done | - | no |
| Dual page rotate, split and invert for webtoon (`pref_dual_page_rotate`, `_split_webtoon`, `_invert_webtoon`) | `ReaderPreferences.kt` | none | missing | S | soft |
| `webtoon_disable_zoom_out`, `always_show_chapter_transition`, `reader_navigation_overlay_on_start`, `reader_tapping_inverted_webtoon` | `ReaderPreferences.kt` | not found | missing (check overlay-on-start) | S | soft |
| Four configurable shortcuts (`reader_shortcut_long_press/double_tap/swipe_left/right`) | `ReaderPreferences.kt` | none (fixed gestures in `reader/tap_navigation.dart`) | missing | S | soft |
| S Pen remote actions | `s_pen_actions.xml` | `android/.../res/xml/s_pen_actions.xml`, `reader_controller.dart` | done | - | no |
| Save image: Pictures/Yorin, folder per manga, ASCII names | `SaveImageNotifier.kt`, `create_folder_per_manga` | `reader_android_options.dart:72-73`, `image_export.dart` | done | - | no |
| Android WebGPU viewer (`webgpu_*`, ~15 settings) | `ui/reader/viewer/webgpu` | `reader/page_enhance.dart` is the stand-in | skipped by decision (WebGPU) | - | soft |
| iOS reader: spreads, panels, Live Text, auto scroll, bookmarks, long capture, filters, sleep timer | `Reader/*` | `features/reader/*` (spreads, panel_detection, auto_scroll, page_bookmarks, long_capture, reader_filters, sleep_timer) | done | - | no |
| Quick auto-scroll row in quick settings | `Reader/ReaderQuickSettingsRows.swift` | `reader_quick_settings.dart` (auto-scroll found, check row) | done (check) | S | no |
| iPad key-command discoverability HUD | `Reader/ReaderKeyboard.swift` | `reader_screen.dart` (keys, no HUD found) | partial | S | no |

## Player

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Player engine choice (Automatic, AVPlayer, mpv), AVPlayer/Media3 path, hybrid router | `Player/PlayerEngineChoice.swift:4`, `AVPlayerEngine.swift`, `HybridPlaybackEngine.swift` | `player/video_player_engine.dart`, `player_engine_router.dart`, `hybrid_player_engine.dart` | done | - | no |
| Picture in Picture hands over the playing item | `Player/PlayerVideoSurface.swift` | `ios/Runner/AppDelegate.swift:369` (`PlayerPipChannel` re-opens the URL in an AVPlayer) | partial (position can jump) | M | no |
| Android PiP on leave, notification and lock-screen controls | `ui/player/PlayerActivity`, `PlaybackService` | `PlaybackBridge.kt`, `MainActivity.kt`, `player_native_ports.dart` | partial (check on device) | M | no |
| Up next card, cellular card, skip chips, subtitle panels, track panels, gestures | `Player/PlayerOverlays.swift:141,369` | `features/player/player_overlays.dart:84-161`, `player_track_panels.dart`, `player_gestures.dart` | done | - | no |
| SubtitleCat | `Player/PlayerSubtitlePanels.swift:201` | none | skipped by decision | - | no |
| Android player prefs: `pref_player_subtitle_*` (colour, size, vertical), `pref_player_audio_language`, `pref_player_background_play` | `PlayerPreferences.kt` | Flutter has its own keys (`player_settings.dart:321`), importer maps 12 of 29 (`legacy_settings_extra.dart:68-79`) | partial | S | soft |
| PiP / Now Playing / AirPlay / Handoff / App Intents | `Player/*`, `SceneDelegate` | `ios/Runner/*` | done | - | no |

## Browse, Sources, Extensions

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Select sources screen (switches, drag order, Match pinned/enabled/none, remembered) | `Browse/MigrationViews.swift:291` | `features/sources/migration_pre_screen.dart` | done | - | no |
| Batch migration options, stop confirmation, Stop searching, retry, wakelock | `Browse/BatchMigrationViews.swift:56-514` | `features/sources/migration_screens.dart:523-840` | done | - | no |
| Migration: "Delete downloads of the old entries" (Migrate mode) | `BatchMigrationViews.swift:77` | none | missing | S | no |
| Migration: background task while batch runs | `BatchMigrationViews.swift:401` | none (wakelock only) | missing | S | no |
| Android migration prefs (`migration_deep_search`, `_hide_unmatched`, `_hide_without_updates`, `_prioritize_by_chapters`, sorting) | `SourcePreferences.kt` | none | missing | S | soft |
| Browse (modern shelves, source listing, filters, swipe actions, duplicate sheet) | `Browse/Modern/*`, `Browse/*` | `features/browse/*` | done | - | no |
| Source lists help page ("What can I add here?", Aidoku/Yorin lists, Suwayomi how-to, installed count per list) | `Browse/SourceListsView.swift:82-163` | folded into `sources/add_source_sheet.dart`, `repositories.dart`; no help text | partial | S | no |
| Repository page: search, status, language, 18+ filters, installs, Update all | `Sources/RepositoryPage.swift` | `features/sources/repository_page.dart`, `repository_filter.dart` | done | - | no |
| Manage sources, source health, languages, install queue, add sheet | `Sources/*` | `features/sources/*` | done | - | no |
| Trusted extensions (`trusted_extensions`) | `SourcePreferences.kt` | imported as `android_pending_trusted_extensions` (`legacy_settings_extra.dart:120`) | done | - | no |
| Android `browse_hide_in_library_items`, `browse_sources_pinned/_last_used`, recent searches, `browse_sources_chip_mode` | `BrowseStylePreferences.kt` | no mapping (`browse_layout.dart:115` has its own pinned key) | missing | S | soft: pinned sources reset |
| Browser transport (hidden WebView) for Cloudflare sources | `WebView/WebViewBrowserTransport.swift` | `app/services/plugins/webview_browser_transport.dart`, override `app/app_services.dart:55` | done for manga sources | - | no |
| Novel plugin browser mode: transport and per-host toggle | `Novels/WebViewNovelBrowser.swift` | `novelBrowserTransportProvider` and `novelBrowserHostsProvider` default to null (`sources/novel/novel_providers.dart:52`, `novels/novel_hooks.dart:156`), no override found | partial (check) | M | soft: Cloudflare novel sites; `novel_browser_hosts` not imported |
| Extension install: PackageInstaller yes, Shizuku installer no | `ExtensionInstaller` + `ShizukuProvider` | `packages/yorin_extensions/.../SystemInstaller.kt:57` ("Shizuku installer is not offered") | partial | M | no (PackageInstaller path works, check on a real APK-extension install) |
| `tachiyomi://add-repo`, `mihon://extension-store`, tracker auth hosts | `AndroidManifest.xml:97-283` | `android/app/src/main/AndroidManifest.xml:98-164` | done | - | no |
| Mihon/Aniyomi extension host on iOS (on-device engine) | `LocalExtensions/*` | n/a | skipped (on-device engine) | - | no |

## Search

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Unified search, scopes, popular rows, per-source 25 s timeout, per-add-on results | `Search/*` | `features/search/*`, `search_logic.dart`, `media/real_media_search_service.dart` | done | - | no |
| Search footnote "Change which sources are searched in Settings > Browse." | `Search/SearchTabView.swift:38` | not found | missing | S | no |
| Android `pref_media_search_history`, `search_*` prefs | `MediaPreferences.kt` | none | missing | S | soft |

## Downloads

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Android SAF download folder and local source (`StorageManager`) | `StoragePreferences.kt`, `StorageManager` | `lib/data/downloads/saf_migration.dart`, `android/.../SafStorage.kt` | partial (code merged; "no emulator to test a SAF change on", PARITY_PLAN.md) | M (test) | yes until tried on a native install with a picked folder |
| Foreground download service, progress and Pause/Resume/Cancel notification | `DownloadWorker`, `DownloadNotifier.kt:92-149` | `android/.../DownloadBridge.kt`, `DownloadActionReceiver`, manifest `FOREGROUND_SERVICE_DATA_SYNC` | done | - | no |
| iOS background URLSession for episode downloads | `MediaDownloads/MediaDownloadEngine.swift:55` | commit e84524f87 (`ios/Runner`, native identifiers) | done | - | no |
| Download settings (parallel limits, remove after read days, keep bookmarked, new unread only, wifi only, cache) | `DownloadPreferences.kt`, `Settings/DownloadSettingsView.swift` | `features/downloads/download_settings_screen.dart`; importer `legacy_settings.dart:165-174` | done (days setting check) | - | no |
| Numeric-id-in-brackets folder names | commits d2443c9fb, 41ec1d933 | `data/downloads/*` (e84.. 41ec1d933) | done (Unicode Cf stripping differs: PARITY_PLAN) | S | soft: a title with zero-width characters resolves to another folder |
| Download cleanup (duplicates, orphans), rolling and auto downloads | `Downloads/DownloadCleanup.swift`, `mihon/feature/cleanup` | `data/downloads/download_automation.dart`, `download_settings_screen.dart` | done (Android Storage screen: check) | S | no |
| Media downloads screen and storage settings | `MediaDownloads/*` | `features/downloads/media_downloads_screen.dart`, `media_storage_settings_screen.dart` | done | - | no |

## Tracking

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| AniList, MAL, MangaUpdates, Kitsu, Hardcover, Shikimori, Bangumi, MangaBaka, Comick, Trakt, Simkl | `Tracking/*`, `MediaTracking/*`, Android `data/track/*` | `data/tracking/*`, `features/tracking/*`, `features/media_tracking/*`; Comick `04ef95fdb` | done | - | no |
| Novel Updates and NovelList (ids 7710, 7711, web login) | `Tracking/NovelSiteTrackers.swift` | `features/tracking/novel_site_login_sheet.dart`, `data/tracking/clients/novel_site_clients.dart` | done | - | no |
| Tracker logins on Android update (tokens, Hardcover, novel-site login) | `__PRIVATE_track_token_*`, `hardcover_account`, `WebLoginAccount` | `data/importer/legacy_secrets.dart` (AniList and the mapped ones move; others expire and ask to log in) | partial | M | soft: Hardcover and novel-site logins ask again |
| iOS tracker Keychain tokens | `TrackingManager` | `data/importer/ios_importer.dart:123-143` | done | - | no |
| "Tracker is ahead" prompt wording, totals suffix | `Tracking/TrackerReadPrompt.swift:102`, `TrackingViews.swift:72,192` | `tracking/tracking_sheet.dart` (check) | partial (check) | S | no |
| Kitsu and MangaBaka score type, `pref_tracker_auth_expired_*` | `TrackPreferences.kt` | `media_track_rules.dart` (Kitsu score found), no setting | partial | S | soft |
| Track library (match whole library, request pacer) | `mihon/feature/tracklibrary`, iOS `Tracking/LibraryTracking*.swift` | `features/tracking/tracker_import/tracker_importer.dart` (library match picker sheet not found) | partial | M | no |

## Settings

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Security: require unlock, lock when idle (6 choices), secure screen | `Settings/MoreSettingsViews.swift:195-215` | `features/settings/security_settings_screen.dart:20-34` | done | - | no |
| `hide_notification_content` | `SecurityPreferences.kt` | `security_settings_screen.dart`, importer | done | - | no |
| Advanced (DoH, default UA, verbose log, redaction, clear database) | `SettingsAdvancedScreen.kt` | `features/settings/advanced_settings_screen.dart:62-121` | done | - | no |
| `pref_high_quality_renderer_key` | `SettingsAdvancedScreen.kt` | none | missing | S | soft |
| Open-source licences | `OpenSourceLicensesScreen.kt` | `settings/platform_screens.dart`, `about_screen.dart` | done | - | no |
| Language picker (English only strings) | `AppLanguageScreen.kt` | `settings/appearance_settings_screen.dart`, `app/app.dart` | done (one language) | L if more languages wanted | no |
| `app_time_format`, `relative_time_v2` | `UiPreferences.kt` | `recents_logic.dart` only | missing | S | soft |
| Debug info, crash log | `DebugInfoScreen.kt`, `CrashActivity` | `platform_screens.dart`, `crash_log.dart` | done | - | no |
| Worker info, backup schema screens | `WorkerInfoScreen.kt`, `BackupSchemaScreen.kt` | none | missing (developer screens) | S | no |
| Contributors with Core team | `Settings/ContributorsView.swift:53` | `features/settings/contributors/*` | done | - | no |
| Appearance, app icon, tab bar style, glass effects, themes | `Settings/AppearanceSettingsView.swift` | `features/settings/appearance_settings_screen.dart`, `app_icon.dart`, `glass_effects.dart` | done | - | no |
| Reading habits settings: "Count the goal" and the PIN footnote | `Habits/ReadingHabitsSettingsView.swift:163,365` | `habits/reading_habits_settings.dart` | done (wording, check) | S | no |
| Stats ("Series by status"), reading insights, year in review | `Settings/StatsView.swift:219`, `ReadingInsights*.swift` | `habits/stats_screen.dart`, `reading_insights.dart`, `year_in_review_screen.dart` | done (check "Series by status") | S | no |
| Send to TV, Continue On, QR sign-in | `Settings/SendToTVView.swift`, `Account/AccountQRSignIn.swift` | `features/settings/settings_destinations.dart`, `features/account/qr`, `app/services/app_tv_transfer_source.dart` | done | - | no |
| Updater (self update, Sidestore source, nightly repo) | `Updater/*` | `features/settings/updater/*` | done (needs `YORIN_UPDATE_REPO=yorinapp/yorin-nightly` at build) | S | yes if the define is forgotten (silent: updates from the stable repo) |
| What's New, onboarding | `WhatsNew/*`, `Onboarding/*` | `features/onboarding/*` | done | - | no |
| Android S/M/L notifications channels and groups | `Notifications.kt:22-86` | `features/notifications/notification_backend.dart` (channels incl. incognito and extension updates) | done | - | no |

## Backup and Sync

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| `.tachibk` backup and restore, automatic backups, Paperback restore | `Settings/BackupSettingsView.swift`, `AutomaticBackups.swift`, `PaperbackRestoreView.swift` | `features/backup/*` | done | - | no |
| "Use this iPhone instead" (leave the picked backup folder) | `BackupSettingsView.swift:82` | not found | missing | S | no |
| Android `autobackup/` under the storage folder | `StorageManager` | read by importer (`android_importer.dart`) | partial | S | no |
| Yorin account sync (rows, realtime, setup mirror) | `Sync/SyncController.swift`, `Account/*` | `data/account/*`, `features/account/*` | done | - | no |
| Folder sync format 3, manga part (`devices/<id>.json`) | `Sync/*`, `MangaData/Sync/SyncApply.swift` | `data/account/folder/manga/*` (commit fd005574a) | done | - | no |
| Folder sync media part (`media/<id>.json.gz`: anime and Movies & TV library, progress) | `MangaData/Sync/MediaSync*.swift`, `docs/media-sync.md` | none under `data/account/folder/` | missing | L | yes for folder-sync users with Anime/Movies & TV: those libraries stop syncing with native and desktop devices |
| Folder sync novels part (`novels/<id>.json.gz`) | `MangaData/Sync/NovelSync*.swift`, Android `NovelSyncFile` | none | missing | M | yes for folder-sync users with novels |
| Folder sync extras: synced settings and custom covers (`x`, `covers/`) | `Sync/SyncedSettings.swift`, `AppSyncExtras.swift` | `sync_model.dart:547-557` keeps other devices' extras untouched, writes none (own extras pass through) | partial | M | soft: settings and covers stop moving between devices; `sync_settings_ledger` not imported |
| Android `folder_sync_*` keys (tree URI, name) | `foldersync` | imported (commit fd005574a) | done | - | no |
| Real-install fixtures, Android | `contracts/fixtures/migration/android` | missing (only `ios`, `defaults.json`, `expected.json`) | missing | M | yes (the Android importer is only unit-tested on seeded databases) |

## Friends (social build)

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| 3D card viewer, drag to turn, flip, zoom, Save front/back | `Cards/CardViewer3D.swift` | `social/ui/card_viewer.dart`, `cards_ui.dart:366-383` | done | - | no |
| Foil shine, card back renderer, rank roulette, pull reveal, confetti, crop retry | `Cards/CardShine.swift`, `CardBackRenderer.swift`, `CardReveal.swift:86` | `social/ui/card_shine.dart`, `card_back_painter.dart`, `card_reveal.dart` | done | - | no |
| Animated card frames, `CardLiveView`, native text drawer, legacy backdrop | `Cards/CardFrameAnimation.swift`, `CardLiveView.swift`, `CardTextDrawer.swift`, `CardLegacyBackdrop.swift` | none | missing | M | no |
| Card album thumb cache, pager and carousel, "All series" scope | `Cards/CardThumbCache`, `CardPagerView.swift`, `CardCarouselLoader.swift`, `CardAlbumView.swift:153` | `cards_ui.dart` album grid | partial | M | no |
| Card print sheet | `Cards/CardPrintSheet.swift` | none | missing | S | no |
| Delete card confirmation | `CardDetailView.swift:43` | `cards_ui.dart:366-380` | done | - | no |
| Card maker crop hint "Pinch and drag to frame the panel" | `Cards/CardMakerSheet.swift:99` | not found | missing (wording) | S | no |
| Arena recaps list, detail, share | `ArenaRecapViews.swift:171-234` | `social/ui/recaps_ui.dart` (commit 50939b9a4) | done | - | no |
| Profile sections (hours, XP, season history, trophies, rival records, genres, top series) | `ArenaProfileSections.swift` | `social/ui/profile_sections.dart`, `player_profile.dart` | done | - | no |
| RollingNumber, Shimmer, LiveBadge, hexagon, tug of war, confetti | `ArenaVisuals.swift`, `FriendsComponents.swift` | `social/ui/arena_widgets.dart`, `card_reveal.dart` | done | - | no |
| ParticleBurst, `LeaguePeriodPicker` | `ArenaVisuals.swift`, `FriendsComponents.swift:90` | none | missing | S | no |
| Genre wars leaderboard, versus bar, tiles, "Crowns", empty state | `ArenaGenreWars.swift:48,266` | `arena_screen.dart:950-990` (`GenreWarsCard`) | partial | M | no |
| Bet panel (Place bet, Closes in, stake rule text), bet history | `ArenaBetViews.swift:12-127` | `arena_screen.dart` (`showBetSheet` action sheet) | partial | S | no |
| Medals page, "Up for grabs", "Player not found", achievements list | `LeagueHonours.swift:40`, `FriendsProfileView.swift:76-138`, `ArenaPlayerProfile.swift:20` | `arena_screen.dart:1031-1177` (titles, cabinet, achievements) | partial | S | no |
| Reset player | `FriendsProfileView.swift:117-138` | `l10n socialResetPlayer` | done | - | no |
| Today store with entries, overtake alerts | `ArenaToday.swift`, `ArenaOvertake.swift` | `arena_screen.dart:562`, `social/core/arena_memory.dart` | done (check) | - | no |
| Suggestions, recommendations, face-off, cover, ledger | `Suggestions*.swift`, `ArenaFaceOff.swift` | `social/ui/suggestions_ui.dart`, `arena_widgets.dart`, `features/account/friends/*` | done | - | no |
| Friends session carry-over (Keychain / Keystore) | `FriendsStore.swift` | `data/importer/friends_session_import.dart` | done | - | no |
| Friends onboarding "This build doesn't know where the Reading Arena lives yet" | `FriendsOnboarding.swift:10` | not found | missing (wording) | S | no |

## Novels

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Novel library, details, browse, plugins, reader (paged/scroll/continuous), TTS-free reader settings, profiles | `Novels/*` | `features/novels/*` | done | - | no |
| Book reader redesign (manga-reader chrome, continuous chapters) | commit 6373e183a, `docs/design/book-reader` | `features/novels/reader/*` | done (check against boards) | - | no |
| PDF viewer: contents sheet, thumbnails, settings sheet | `Novels/NovelPDFSheets.swift` | `features/novels/reader/novel_pdf_screen.dart`, `novel_pdf_model.dart` (pdfrx) | partial (check contents and thumbnails) | M | no |
| Android novel prefs: reader settings v2, profiles, continuous, WPM (imported); per-novel reader settings, pace, keep screen on, volume keys, library filters/sort desc, PDF view | `NovelPreferences.kt` | imported `legacy_settings_extra.dart:101-107`; the rest unmapped | partial | S | soft |
| Novel Updates and NovelList trackers | see Tracking | done | done | - | no |
| OPDS servers and book servers | `Novels/Books/*`, Android `pref_opds_servers` | `features/novels/books/*` | done in-app; Android list not imported (see Migration) | - | yes (Migration) |

## Anime and Movies & TV

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| CloudStream extensions by type, Watching from follows the chosen extension, one-transaction source move | commits 35484685d, 13ff55b9d, a5e5e63ad | `features/media_sources/anime_*`, `sources/media/*`; fixtures `cloudstream-anime` | done | - | no |
| Episodes grouped into seasons with the picker | commits e08633460, 38532297c | `features/media_show/show/*`; fixture `episode-seasons` | done | - | no |
| Source icon and kind badge (Watching from, Where to watch, Play sheet, Playing from) | `Media/WatchSource*.swift` | commit d26bdd55c, `media_sources/*`, `player/player_offers.dart` | done | - | no |
| Where to watch lists the origin source first | commit a99113f21 | `media_sources/anime_where_to_watch.dart` | done | - | no |
| CloudStream add-on companion: update gate, failure reasons, Remove repository, Update all, 60 s lanes, wake and retry | commits aa7b444cc, f2562d724, a7d9bf722 | `features/cloudstream_companion/*`; `22522ece6`, `78112ae2d` | done | - | no |
| Other add-ons get IMDb/TMDB ids for engine titles (meta ids, else Cinemeta name and year match) | commits 714ac0ac4, dd82bad69 | `features/media_sources/stream_lookup.dart` (`cinemeta` found, id-from-meta rule: check) | partial (check) | S | no |
| Media library Display sheet, per-mode layouts, continue-watching row, group seasons | `Media/MediaLibrarySheets.swift:193-246` | `features/media_library/media_library_sheets.dart:369-385` | done (captions differ) | S | no |
| Media sources hub: Jellyfin, Suwayomi, Yorin server, shares, Nuvio, TorBox, torrent | `Media/*`, `YorinServer/*` | `features/media_sources/sources_hub_screen.dart`, `media_providers/*` | done in-app | - | no |
| Android media prefs: per-title (hashed) settings, `pref_media_library_sort_desc/source/tab`, `pref_media_search_history`, `pref_media_continue_hidden`, `pref_media_anime_season_extras`, season cards | `MediaPreferences.kt` | unmapped | missing | M | soft: Android users' media library view state resets |
| Stremio add-ons and Stremio import | `Media/Stremio/*`, `StremioImport/*` | `features/stremio/*`, `stremio/import/stremio_importer.dart` | done | - | no |
| Torrent streaming prefs (VPN, cache GB) | `pref_torrent_*` | `media_providers/torrent/torrent_settings.dart:24` (iOS key names); Android keys unmapped | partial | S | soft |
| Android TV: servers row, manage sources, sources picker, manga browse | `mihon/feature/tv/Tv{Servers,ManageSources,SourcesPicker,MangaBrowseScreen}.kt` | `features/tv/*` (2.3k lines against 4.3k): home, anime, movies, manga entry and search; Manga page opens the normal Browse route | partial | M | no (TV users lose the servers row and manage-sources page) |

## Android-only

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| Updates home-screen and lock-screen widgets under the native receiver names (and Samsung cover) | `presentation-widget` | `android/.../UpdatesWidgets.kt`, manifest `:325-336`, `features/recents/updates_widget_sync.dart` | done | - | no (check a placed widget survives the update) |
| Static shortcuts (continue_reading, today, shiori_cards, show_library) | `res/xml/shortcuts.xml` | `android/app/src/{plain,friends,nightly}/res/xml/shortcuts.xml` | done (the `main` source set has no `shortcuts.xml`; the manifest points at the flavors') | - | no |
| Install permissions, battery-optimisation prompt, wifi state | manifest | `AndroidManifest.xml:15-37` | done | - | no |
| Shizuku extension installer | `ShizukuProvider` | not offered | missing | M | no |
| `DeepLinkActivity` intents (SEARCH, SEND, APPLICATION_PREFERENCES), `.tachibk` open | manifest `:151-180` | `DeepLinkActivity.kt`, `DeepLinks.kt`, `MainActivity` | done | - | no |
| Launcher component `eu.kanade.tachiyomi.ui.main.MainActivity` kept as alias | manifest | `AndroidManifest.xml` primary alias | done | - | no |
| Tablet UI mode | `UiPreferences.kt` | `design/adaptive_layout.dart`, `appearance_settings_screen.dart` | done | - | no |
| Notification actions, progress, extension updates, incognito channel | `LibraryUpdateNotifier.kt`, `Notifications.kt` | `features/notifications/*`, `local_notifications_backend.dart:167` | done | - | no |
| WebView cookies (HttpOnly `cf_clearance`) shared with sources | `WebViewActivity` | commit 5ab35540d | done | - | no |
| Android `allowBackup="false"`, keystore secret migration | manifest, `legacy_secrets` | `legacy_android_stores.dart`, manifest | done | - | no |
| Library CSV export | `LibraryExporter.kt` | `features/backup/library_csv_export.dart` | done | - | no |

## iOS-only

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| App Intents (six), Spotlight, Handoff, quick actions, Now Playing, PiP, AirPlay, Live Text, BG tasks | `Info.plist`, `SceneDelegate` | `ios/Runner/*` | done | - | no |
| iPad sidebar shell and adaptive layouts | `Shell/SidebarShell.swift`, `Common/AdaptiveLayout.swift` | `app/sidebar_shell.dart`, `design/adaptive_layout.dart` | done | - | no |
| Launch screen (LaunchBackground, mark, intro sweep) | `Theme/*` | commit 17b7ab5b5 | done | - | no |
| Info.plist keys (`YorinUpdateRepo`, `YorinSidestoreSource`, `ShioriUpdateAsset`, `YorinNightlyLabel`, `TMDBReadToken`, `YorinAccountKey/URL`) | `Info.plist` | dart-defines (`app/bootstrap.dart:146-182`) | partial (`YorinSidestoreSource` and `ShioriUpdateAsset` have no define; release must pass every one) | S | yes if one is forgotten (TMDB or sign-in silently off) |
| On-device Mihon/Aniyomi/CloudStream engine (runtime download, "Install on this iPhone") | `LocalExtensions/*`, `YorinServer/*` | n/a (needs an engine Flutter lacks; the release runtime xcconfig is open) | skipped | - | no |
| tvOS app | `apps/ios/App/TV` | stays native | skipped | - | no |

## Migration and in-place update

| Feature | Native | Flutter | Status | Size | Blocks Nightly |
| --- | --- | --- | --- | --- | --- |
| iOS importer: UserDefaults, Keychain, folders, cookies, bookmarks | `Preferences/*` | `data/importer/ios_importer.dart`, `ios_import_keys.g.dart`; fixture `contracts/fixtures/migration/ios` | done | - | no |
| Android importer: database, shared_prefs, Keystore secrets, trusted extensions, sync folder, SAF downloads | `StoragePreferences`, `yorin_account` | `data/importer/android_importer.dart`, `legacy_*`, `saf_migration.dart` | partial (see next rows) | - | see below |
| Android server lists: Jellyfin (`pref_media_servers`), Suwayomi (`pref_suwayomi_servers`), Yorin server (`pref_yorin_servers`), OPDS (`pref_opds_servers`), shares, and their Keystore passwords/tokens | `JellyfinBindings.kt:39`, `SuwayomiBindings.kt:31`, `YorinServerBindings.kt:62`, `OpdsBindings.kt:23` | no reader (`legacy_android_stores.dart:17` says they stay behind) | missing | M | **yes** (every server must be re-added and its password retyped) |
| iOS: server lists (`media.servers`, `yorin.servers`, `manga.suwayomi.servers`) | `Media/*Servers*` | imported by key name; Swift-encoded shapes "checked only by reading the code" (PARITY_PLAN) | partial (no real-install fixture) | S | soft |
| Android per-title and media prefs, library columns, browse pinned (above) | | raw copy only | missing | M | soft |
| Android real-install fixtures (databases and `shared_prefs`) | `contracts/fixtures/migration/android` | missing | missing | M | **yes** (importer untested on a real install) |
| Android end-to-end check on an emulator (update over native) | | not run ("no emulator", PARITY_PLAN.md) | missing | M | **yes** |
| Native Nightly is `app.yorin.nightly`, versionCode `yyMMddNN` (about 26122201), update repo `yorinapp/yorin-nightly`, assets `YorinNightly*.apk` and `YorinNightly.ipa` (`docs/nightly.md:24-55`) | `apps/android/app/build.gradle.kts:37-51,238` | `android/app/build.gradle` `nightly` flavor (`app.yorin.nightly`); `-Pyorin.inPlace` only enforces a versionCode above 84, which is far below a nightly's `yyMMddNN`: an APK with `+85` would be refused as a downgrade | partial | S | **yes**: the Nightly build must use `--build-number` at least the last native nightly's yyMMddNN, the native signing key (the release key stays on the Mac), and asset names `YorinNightly*` |
| Release pipeline for the Flutter Nightly | `docs/nightly.md`, `.github/workflows/release-*.yml` | no workflow, `just` task or script builds Flutter flavors; `tool/ios_identity.sh nightly` and `tool/check_ipa_identity.sh` exist but nothing calls them | missing | M | **yes** |
| Nightly URL scheme defines (`yorinnightly` on Android, `yorin-nightly` on iOS), `YORIN_UPDATE_REPO`, `YORIN_NIGHTLY`, `YORIN_NIGHTLY_LABEL`, TMDB token, account config | `Info.plist`, gradle | code reads them (`bootstrap.dart:146-183`); `tool/build_defines.sh` | partial (not wired to a release) | S | **yes** if one is missing |
| iOS nightly: unsigned IPA re-signed by SideStore; SideStore source lists "Yorin Nightly" (`app.yorin.ios.nightly`) | `docs/nightly.md:28-30,47-48` | `tool/ios_identity.sh nightly`, `check_ipa_identity.sh` (checks build number above 84: a nightly iOS CFBundleVersion must beat the native nightly's) | partial | S | **yes** (build number rule) |
| iOS extension runtime for release builds (`YorinRuntime.xcconfig`: manifest URL, public key, `minimumVersion`) | `LocalRuntimeDownload` | open (PARITY_PLAN "Before the switch") | missing | S | no for manga (JS sources and Settings still work); the on-device engine is skipped anyway |
| Pre-switch backup written by the last native release (`pre-flutter-<date>.tachibk`) | native release | Flutter side `data/importer/pre_switch_backup.dart`, `migration_safety.dart` | done (needs the native release that writes it) | - | no |
| "Android import notice" and iOS migration review | n/a | `app/android_import_notice.dart`, `app/ios_migration_review.dart` | done | - | no |

---

## Counts

Counted from the rows above (rows marked n/a, "skipped" or "-" with nothing to port are counted separately).

| Status | Rows |
| --- | --- |
| done (including "done, check") | 89 |
| partial | 31 |
| missing | 30 |
| skipped / n/a | 6 |

156 rows in all.

## Prioritized list

### A. Blockers for the Nightly switch (installing over the native Nightly)

1. **Nightly versionCode and signing.** The native Nightly's versionCode is `yyMMddNN`; a Flutter APK built with the
   `+85` pubspec build number is refused as a downgrade. Build with `--build-number` above the last native nightly
   (and above 84 for the in-place guard), sign with the native release key, name the assets `YorinNightly*.apk` and
   `YorinNightly.ipa`, and point `YORIN_UPDATE_REPO` at `yorinapp/yorin-nightly`. iOS: the same for CFBundleVersion;
   `tool/check_ipa_identity.sh` only knows "above 84". (S)
2. **A release pipeline for Flutter flavors** (nothing in `.github/workflows` or the `justfile` builds Flutter): call
   `tool/ios_identity.sh nightly`, `check_ipa_identity.sh`, pass every dart-define (`YORIN_URL_SCHEME`,
   `YORIN_NIGHTLY`, `YORIN_NIGHTLY_LABEL`, `YORIN_UPDATE_REPO`, TMDB and account defines). (M)
3. **Android server lists and their secrets** (Jellyfin, Suwayomi, Yorin server, OPDS, shares): not imported, so every
   server must be added again. (M)
4. **Android real-install fixtures and an emulator end-to-end run** (also exercises SAF downloads and the local
   source in a picked folder, "no emulator" so far). (M)
5. **Folder sync: media and novels files** (`media/<id>.json.gz`, `novels/<id>.json.gz`): Anime, Movies & TV and
   novel libraries stop syncing with native and desktop devices for folder-sync users. (L + M)
6. **Folder sync extras** (synced settings and covers, ledger) so settings and custom covers keep moving. (M, soft)
7. **Android tracker logins** beyond AniList (Hardcover, novel sites) ask for a new login. (M, soft)
8. **Android preference sets with no Flutter setting** (library columns, random sort, category tabs, per-title Watching
   from and origin add-on, media library view state, browse pinned sources, player subtitle style, torrent, novel
   per-title settings): the raw copy is kept but ignored. Map the cheap ones first (pinned sources, columns, subtitle
   style). (M, soft)
9. **iOS Swift-encoded server lists** (`media.servers`, `yorin.servers`, `manga.suwayomi.servers`) need a real-install
   fixture. (S)

### B. Most visible gaps (once on the Nightly)

1. TV: servers row, manage sources, sources picker and manga browse screens on Android TV (M).
2. Android reader leftovers: shortcuts, webtoon zoom-out, always show chapter transition, dual-page rotate/split for
   webtoon (S each).
3. Migration: "Delete downloads of the old entries", background task, Android migration options (S).
4. Novel plugin browser mode: per-host toggle and transport provider look unwired (M, check).
5. Android PiP on leave and iOS PiP hand-over (M each; check on device).
6. Friends: genre wars leaderboard and tiles, bet panel and history, medals page, card album pager and thumb cache,
   print sheet, animated frames (M and S).
7. Track library: the match picker sheet (M).
8. Android Library and Updates preferences (columns, random sort, swipe actions, default chapter filters, updates
   filters) (M).
9. Source lists help page ("What can I add here?", Suwayomi how-to) and the Search and Backup wording rows (S).
10. Shizuku installer (M).
11. PDF reader contents and thumbnails check (M).
12. `app_time_format` and relative-time settings, `pref_high_quality_renderer_key` (S).
13. iPad key-command HUD in the reader (S).
14. Worker info and backup schema developer screens (S).
15. More languages: only English `.arb` exists (L).
