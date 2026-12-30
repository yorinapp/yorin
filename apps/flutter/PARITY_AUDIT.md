# Flutter parity audit (22 Dec 2026)

Read-only audit of `apps/flutter` against native iOS (`apps/ios`, main) and native Android (`apps/android`). Not covered
here (other agents are porting them): the native commits since `5df88b817` (anime/CloudStream sources, novels,
robustness) and the safe-update work (`PARITY_PLAN.md` "In-place update" and "Native work on main since the split").

## How it was done

- Read `docs/PARITY.md`, `PARITY_PLAN.md`, `PORT_INVENTORY.md`.
- Name scan: every top-level Swift type in `apps/ios/App` looked up in `lib/` (files where most types have no Dart
  counterpart are listed in the Friends, Browse and Player sections).
- String scan: every user-visible SwiftUI string (Text, Button, Toggle, Section, alert, ...) looked up in `lib/` and the
  `.arb` files. About 220 of roughly 6,000 were missing and most are interpolated or iOS-only wording. The real gaps
  behind the rest are below. The Flutter port is closer to native than the file counts suggest: App Intents, Spotlight,
  Handoff, PiP, Now Playing, Live Text, BG tasks, the Info.plist keys and the Android deep-link intents are all there.
- Android: every preference key in the native `*Preferences.kt` files (347) looked up in `lib/` by name and by concept,
  then the manifest, shortcuts, notifications, widgets, settings screens and trackers.
- Not done: a click-through of both apps. Where a row says "check", the code was not enough to be sure.

Size: S under a day, M a few days, L a week or more. "Blocks update" means a user who updates in place from the native
app loses data or a thing they have set up, as opposed to a feature that is merely less rich. Nothing was changed in
the code.

Things native iOS does not have, so nothing to port: WidgetKit widgets, Live Activities, a share extension, CarPlay,
Siri beyond the six App Shortcuts (ported). iOS has no extension targets besides tvOS, which stays native.

## 1. Friends (social build, iOS `App/Friends`, 22k lines; Flutter `lib/social`, 13k, of which 4.5k UI)

The logic (`social/core`) is ported. The gap is the presentation layer.

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| F1 | `Cards/CardViewer3D.swift`, `CardViewerScene.swift`, `CardViewerController.swift`, `CardSpin.swift`, `CardMotion.swift` (SceneKit 3D card, drag to turn, double-tap to flip, pinch zoom, Save image, gyro tilt) | `social/ui/cards_ui.dart` (flat `CardFace`, Flip button, `Matrix4` zoom) | No 3D viewer, no tilt, no spin physics, no "Drag to turn" hint, no Save image from the viewer | L | no |
| F2 | `Cards/CardShine.swift`, `CardLiveView.swift`, `CardFrameAnimation.swift`, `CardTextDrawer.swift`, `CardBackRenderer.swift`, `CardBackArt.swift`, `CardLegacyBackdrop.swift`, `CardLayout.swift` | missing (`_CardBack` and `CardFace` only) | Foil/glint effect layers, animated frames, native text drawing, procedural card back designs and palettes | L | no |
| F3 | `Cards/CardReveal.swift:86` (`CardRevealView`, `RankRouletteView`, forging shimmer, "The judge is studying your panel", "Try another crop"), `CardRankProgress.swift` | `cards_ui.dart:_revealed` (a plain reveal) | Pull animation, rank roulette, rank-progress section, crop retry | M | no |
| F4 | `Cards/CardAlbumView.swift` (`CardMiniature`, `CardThumbCache`, grade counts, "All series" scope), `CardPagerView.swift`, `CardCarouselLoader.swift` | `cards_ui.dart` album grid | No thumbnail cache, no card pager/carousel, fewer scopes | M | no |
| F5 | `Cards/CardPrintSheet.swift`, `CardRenderUpload.swift`, `CardDetailView.swift:43,90` ("Delete this card?", "Save front/back") | `cards_ui.dart:CardDetailScreen` | No print sheet, no Save front / Save back, no delete confirmation (check) | M | no |
| F6 | `ArenaRecapViews.swift:171-234` (`ArenaRecapsView` list "Weekly recaps", `ArenaRecapDetailView`, `WeekRecapShareButton`, "Recap not found") | `arena_screen.dart:612` (`ArenaRecapCard` only) | No recaps history list, no recap detail or share | M | no |
| F7 | `ArenaProfileSections.swift` (`HourStrip`, `XPOverTime`, `SeasonHistory`, `TrophyList`, `RivalRecords`, `GenreBreakdown`, `TopSeriesCovers`) | `player_profile.dart` (579 lines; `TopSeriesCard` only) | The profile sections for hours read, XP curve, season history, trophies, rival records and genre breakdown are missing | M | no |
| F8 | `ArenaVisuals.swift` (`RollingNumber`, `Shimmer`, `LiveBadge`, `ParticleBurst`, `HexagonShape`, `TugOfWarBar`), `FriendsComponents.swift:90,132` (`LeaguePeriodPicker`, `ConfettiView`) | `arena_widgets.dart` (hexagon and tug of war only) | No rolling numbers, particle bursts, confetti, shimmer, live badge | S | no |
| F9 | `ArenaGenreWars.swift:266` (`GenreLeaderboard`, `VersusBar`, `GenreTile`, "Crowns") | `arena_screen.dart:991` (`GenreWarsCard`, 40 lines) | Genre wars is a card, not the leaderboard and tiles | M | no |
| F10 | `ArenaBetViews.swift:12,69,127` (`ArenaBetPanel`, `BetSheet`, `BetHistory`) | `arena_screen.dart:775` (`showBetSheet`, an action sheet) | Works, but no panel, no bet history, no live countdown | S | no |
| F11 | `LeagueHonours.swift` ("Up for grabs"), `FriendsProfileView.swift:76-138` ("Your medals", achievements list, reset player), `ArenaPlayerProfile.swift:20` ("Player not found") | `arena_screen.dart:1168` (`ArenaAchievementsCard`), `LeagueTitlesCard` | Medals page and the unclaimed-honours state are missing (check) | S | no |
| F12 | `ArenaToday.swift` (`ArenaTodayStore`, `TodayEntry`), `ArenaOvertake.swift` | `ArenaTodayCard` | Today store with entries is thinner (check) | S | no |

## 2. Player

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| P1 | `Player/PlayerEngineChoice.swift:4-45` (Automatic, Always AVPlayer, Always mpv), `AVPlayerEngine.swift`, `HybridPlaybackEngine.swift`, `LegibleOutputBridge.swift`, `AudioBoostTap.swift` | `settings/watching_player_section.dart:137` (the picker exists), `features/player/player_providers.dart:9` (`MediaKitEngine` only) | The "Player engine" setting is cosmetic: every stream plays on libmpv. No AVPlayer for HLS/MP4: HDR / Dolby Vision, system AirPlay video, lower battery and the native PiP path differ, and the picker's footer promises otherwise | L | soft: playback works, but HDR and battery regress |
| P2 | `Player/PlayerVideoSurface.swift` (`PlayerPiP` on `AVPlayerLayer`) | `ios/Runner/AppDelegate.swift:320` (`PlayerPipChannel` re-opens the URL in a second AVPlayer) | PiP restarts the stream in another player instead of handing over the playing item (position and track state can jump) | M | no |
| P3 | Android `ui/player/PlayerActivity` + `PlaybackService` (Media3, `MediaSessionService`, notification controls, `pref_player_pip_on_leave`, `pref_player_background_play`) | `android/.../PlaybackBridge.kt`, `MediaPlaybackService` | Check: lock-screen and notification transport controls and PiP-on-leave on Android; Media3 offline download service has no counterpart (see section 6) | M | no |
| P4 | `Player/SubtitleOverlay.swift`, `PlayerSubtitlePanels.swift:201` (SubtitleCat) | `player_subtitle_overlay.dart` | SubtitleCat is out of scope by decision; the other panels are there | S | no |

## 3. Shell, iPad, platform

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| S1 | `Shell/SidebarShell.swift` (sidebar with tabs, library categories and download queue in a regular-width window), `Common/AdaptiveLayout.swift` (iPad cover sizes, form-sized sheets, pointer lift) | `app/shell.dart` (tab bar only; the project targets iPad: `TARGETED_DEVICE_FAMILY "1,2"`) | No iPad sidebar shell, no larger cover grids, no form sheets | L | no, but iPad users get a phone layout |
| S2 | `Library/LibrarySplit.swift:7-29` (library and series side by side from 1000 pt) | missing | No three-column library on wide windows | M | no |
| S3 | `Shell/TitleBar.swift:107` ("Customize page...", menu order) and `Settings/TitlePageEditor.swift:73,177,226` | `settings/title_pages_screen.dart`, `title_page_layout.dart` | Wording and the "Next to the menu as one glass capsule" option differ (check on device) | S | no |
| S4 | Android `ui/main/MainActivity` `tablet_ui_mode` (`UiPreferences.kt`), `ui/main` tablet layouts | missing | No tablet UI mode on Android | M | no |
| S5 | `Info.plist` keys `YorinUpdateRepo`, `YorinSidestoreSource`, `ShioriUpdateAsset`, `YorinNightlyLabel`, `TMDBReadToken`, `YorinAccountKey/URL` | dart-defines (`bootstrap.dart:146-154`, `tmdb_client.dart:271`, `account_providers.dart:17`) | Equivalent, but the release workflow must pass every define; a build missing `TMDB_READ_TOKEN` or the account config silently loses TMDB or sign-in. `YorinSidestoreSource` and `ShioriUpdateAsset` have no define (updater source) | S | yes if a define is forgotten (check in release wiring) |

## 4. Library, browse, sources

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| B1 | `Browse/BatchMigration.swift` (459), `BatchMigrationViews.swift:56-514` (options sections, "Stop migrating?", keep-open note, Back to list, Stop searching, "Tap to search manually", background task `:401`), `MigrationViews.swift:291-301` (Select sources: Match pinned / enabled / none, "Top match: N chapters") | `sources/migration_screens.dart:555-840` (`BatchMigrationScreen`), `migration_logic.dart` (195) | The batch flow exists but is a fraction of native: no source selection menu, no stop confirmation, no background task, no top-match chapter counts | M | no |
| B2 | `Browse/SourceListsView.swift:82-163` ("What can I add here?", Aidoku lists, Suwayomi how-to, Add list) | `sources/add_source_sheet.dart`, `sources_catalog.dart` | The Aidoku/Yorin source-list page and its help text are folded into the Add sheet (check there is a list of added lists with the installed count) | S | no |
| B3 | `WebView/WebViewBrowserTransport.swift` (`BrowserPagePool`, `BrowserFetchScript`), novel `WebViewNovelBrowser.swift` | `sources/novel/novel_providers.dart:51` (`novelBrowserTransportProvider` returns null) | Novel plugins that need the browser (Cloudflare) cannot use it; per-host browser mode is not mapped (`novel_browser_hosts`) | M | soft |
| B4 | `Sources/SourcesDebugSample.swift`, `Browse/Modern/BrowseDebugSeed.swift` | n/a | Debug only | - | no |
| B5 | Android `SourcePreferences`: `migration_deep_search`, `migration_prioritize_by_chapters`, `migration_hide_unmatched`, `migration_hide_without_updates`, `pref_migration_sorting/direction`, `browse_hide_in_library_items`, `trusted_extensions` | missing (no matching Flutter settings) | Android users' migration options, "hide in-library items" in browse and trusted-extension list are not read or shown | M | yes for `trusted_extensions` (APK extensions would ask again); rest soft |
| B6 | Android `LibraryPreferences`: random sort + seed, `pref_library_columns_portrait/landscape`, `display_category_tabs`, `categorized_display`, `mark_duplicate_read_chapter_read`, `default_chapter_*` (filter/sort/display defaults), `pref_chapter_swipe_start/end_action`, `pref_hide_missing_chapter_indicators`, `library_show_updates_count`, `pref_update_library_manga_titles` | partially mapped (iOS names); random sort, per-orientation columns, mark-duplicate-read and the default chapter filters have no Flutter setting | Library preferences users set on Android are dropped on update (random sort, columns, defaults) | M | soft (settings lost) |
| B7 | Android `UpdatesPreferences`: `pref_filter_updates_*`, `collapse_grouped_updates`, `UpcomingPreferences` category filters | `recents/recents_options.dart` | Updates-tab filters are iOS-shaped; the Android ones are not imported | S | soft |

## 5. Reader (manga)

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| R1 | Android `ReaderPreferences.kt`: `landscape_zoom`, `pref_vertical_navigator(+_on_left,_height)`, `pref_show_reading_mode`, `reader_show_page_pill`, `reader_hide_controls_on_scroll`, `reader_hide_threshold`, `pref_reader_flash(+_duration,_interval,_mode)` (e-ink flash), `cutout_short`, `webtoon_disable_zoom_out`, `always_show_chapter_transition`, `pref_enable_double_tap_zoom_webtoon`, `reader_navigation_overlay_on_start` | missing (no keys, no UI) | Android-only reader settings are absent: vertical navigator, page pill, e-ink flash, landscape zoom, hide-controls-on-scroll, overlay on start | M | soft |
| R2 | Android `skip_read`, `skip_filtered`, `skip_dupe` (skip chapters when going next/previous) | missing | No skip-read / skip-filtered / skip-duplicate on chapter change | S | soft |
| R3 | Android dual page: `pref_dual_page_split(_webtoon)`, `_invert`, `_rotate`, `pref_dual_page_view`; iOS `ReaderSpreads.swift` | `reader/spreads.dart` | iOS spreads are ported; Android's split/rotate options (split wide pages, rotate) are not | M | soft |
| R4 | Android `webgpu_*` (WebGPU viewer: upscaler, downscaler, filters, transitions, minwidth, gap, crop mode) | missing | The Android WebGPU reader viewer and its ~15 settings have no counterpart (Flutter uses its own `page_enhance.dart`) | L | soft |
| R5 | Android `reader_shortcut_long_press/double_tap/swipe_left/right`, `reader_volume_keys(+_inverted)`, `reader_tapping_inverted_webtoon`, `pref_enable_transitions_key` | `reader/tap_navigation.dart`, `reader_screen.dart` (hardware keys) | Check: volume-key paging, inverted taps for webtoon and the four configurable shortcuts | S | soft |
| R6 | `ReaderKeyboard.swift` (`ReaderKeyCommands`), `ReaderTouchState.swift` | `reader_screen.dart` (key handling), gesture arena | Behaviour equal as far as the code shows; check iPad key commands (the discoverability HUD) | S | no |
| R7 | Android `create_folder_per_manga`, `disallow_non_ascii_filenames`, `pref_enable_chapter_name_hash`, `save_chapter_as_cbz` (image save and download naming) | `download_paths.dart` | Save-image folder per manga and non-ASCII filename option are missing | S | no |

## 6. Downloads

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| D1 | `MediaDownloads/MediaDownloadEngine.swift:55` (`URLSessionConfiguration.background`), `Downloads/QueueDownloads.swift:92` (BG task) | `data/downloads/media_download_engine.dart:2` (Dio, in process) | Episode downloads stop when the app is suspended or killed; native keeps going on a background session | M | no, but a clear regression |
| D2 | Android `DownloadWorker` (WorkManager foreground), `MediaDownloadService` (Media3 `DownloadService` + `PlatformScheduler`), manifest `FOREGROUND_SERVICE_DATA_SYNC` | `android/.../AndroidManifest.xml` (only `FOREGROUND_SERVICE_MEDIA_PLAYBACK`), no download service | Android chapter and media downloads do not run as a foreground service: they stop in the background, no progress notification | L | no, but a clear regression |
| D3 | Android `DownloadNotifier.kt:92,97,149` (Pause, Resume, Cancel actions), `DownloadPreferences`: `download_new_unread_chapters_only`, `remove_after_read_days`, `pref_remove_bookmarked`, `download_parallel_source_limit`, `download_parallel_page_limit`, `pref_download_only_over_wifi_key`, `auto_clear_chapter_cache` | `download_settings.dart` | Parallel source/page limits, remove-after-read-days, keep-bookmarked and download-only-new-unread are missing | M | soft |
| D4 | Android `StorageManager` (SAF folder): downloads, `local/`, `autobackup/` | listed in `PARITY_PLAN.md` as open | Already tracked: downloaded chapters and the local source show empty | L | yes (tracked) |
| D5 | `Downloads/DownloadCleanup.swift`, `RollingDownloads.swift`, `AutoDownloads.swift`; Android `mihon/feature/cleanup` | `download_automation.dart` | Present; check the Android cleanup screen (duplicates, orphaned files) | S | no |

## 7. Notifications

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| N1 | Android `LibraryUpdateNotifier.kt:85,265,276,288` (View chapters, Mark as read, Download actions, grouped per series), `DownloadNotifier`, `SaveImageNotifier.kt:83` (Share, Delete), `Notifications.kt:22-86` (backup progress/complete, library progress/errors, incognito mode, extension updates channels) | `notifications/plugins/local_notifications_backend.dart` (no `AndroidNotificationAction` anywhere) | No notification actions, no progress notifications for library update, backup or download, no incognito-mode notification, no extension-update notification; only the three shared channel ids were kept | M | no |
| N2 | Android `SecurityPreferences.hide_notification_content` | missing | The "hide notification content" setting is gone | S | soft |
| N3 | iOS `UpdateNotifications.swift`, `MediaUpdateNotifier.swift`, `ArenaAlerts.swift` | `notifications/*` | Equivalent. No notification actions exist on native iOS either | - | no |

## 8. Settings and Android-only screens

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| A1 | Android `SettingsAdvancedScreen`: `doh_provider` (DNS over HTTPS), `default_user_agent`, `verbose_logging`, `redact_sensitive_headers`, `ClearDatabaseScreen`, `pref_high_quality_renderer_key` | `settings/advanced_settings_screen.dart` | DoH, default user agent, verbose logging, header redaction and HQ renderer are missing (clear database exists) | M | soft (DoH users silently lose it) |
| A2 | Android `about/OpenSourceLicensesScreen.kt` | missing (no `showLicensePage` and no licenses screen) | Open-source licences page (Apache-2.0 / Mihon credit is a licence obligation) | S | yes for the licence credit if public |
| A3 | Android `appearance/AppLanguageScreen.kt` (per-app locale), `app_time_format`, `relative_time_v2` | missing; only English `.arb` | No language picker and no time format / relative-time settings | M | no |
| A4 | Android `debug/DebugInfoScreen`, `WorkerInfoScreen`, `BackupSchemaScreen`, `crash/CrashActivity` (crash screen with share log) | missing | No debug info, worker info or crash screen | M | no |
| A5 | Android `data/export/LibraryExporter.kt` (CSV export of the library) | missing | No library CSV export | S | no |
| A6 | Android `SettingsTorrent`, `SettingsTorBox`, `SettingsMediaDownloads` screens: `pref_torrent_streaming`, `pref_torrent_require_vpn`, `pref_torrent_cache_gb`, `pref_media_cache_*_mb`, `pref_media_download_*` | `settings/watching_player_section.dart`, `media_storage_settings_screen.dart` | Mostly present (iOS equivalents); check VPN requirement and cache sizes map | S | soft |
| A7 | iOS `Settings/ContributorsView.swift:53,81-83` ("Core team", "Yorin core team") | `settings/contributors/` | The core-team section and its text are missing | S | no |
| A8 | iOS `Settings/LibrarySectionsView.swift`, `ReadingInsights*.swift`, `Settings/StatsView.swift:219` ("Series by status") | `settings/library_sections.dart`, `habits/reading_insights.dart`, `stats_screen.dart` | "Series by status" stats card not found (check) | S | no |
| A9 | `Habits/ReadingHabitsSettingsView.swift:163,365` ("Count the goal", sync footnote), `YearInReview.swift:112` | `habits/reading_habits_settings.dart` | Two strings missing: likely reworded (check) | S | no |

## 9. Trackers

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| T1 | Android `data/track/comick` | missing (no Comick tracker) | Comick tracks on the Android library are kept in the database but show no tracker | M | soft |
| T2 | Android `data/track/novelupdates`, `novellist`, iOS `Tracking/NovelSiteTrackers.swift`, `NovelTrackerAPI.swift` | partial (`novellist` 2 files) | In the batch 2 work already assigned (not duplicated here) | - | - |
| T3 | iOS `Tracking/TrackerReadPrompt.swift:102`, `TrackingViews.swift:72,192` ("N ahead of what's read here", chapter totals) | `tracking/tracking_sheet.dart` | The "tracker is ahead" prompt wording and the totals suffix are missing (check) | S | no |
| T4 | Android `pref_auto_update_manga_on_mark_read`, `kitsu_score_type`, `mangabaka_score_type`, `pref_tracker_auth_expired_*` | `tracking_options.dart` | Kitsu and MangaBaka score types and auto-update-on-mark-read are not mapped (check) | S | soft |
| T5 | iOS tracker logins (tracked in `PARITY_PLAN.md`): Hardcover and novel-site logins on Android | open in plan | Already tracked | - | yes (tracked) |

## 10. Media, anime, servers, novels

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| M1 | `Media/MediaLibrarySheets.swift:193-246` ("Continue watching row" toggle, "Downloaded episodes" badge, "One entry per show, seasons inside") | `media_library/media_library_sheets.dart:369,385` | Controls exist; the captions and footers differ (wording) | S | no |
| M2 | `Media/WatchSourceIcon.swift`, `WatchSourceKind.swift`, `WatchSourceInfo.swift` | missing | Source icon and kind badge: in batch 1 (assigned) | - | - |
| M3 | `Media/MediaRoutes.swift`, `Media/MediaLibraryDisplayPrefs.swift` | `media_library_state.dart` | Mapped (check the iOS pref names in the importer) | S | soft |
| M4 | `Novels/NovelPDFKitView.swift`, `NovelPDFSheets.swift` ("Opening...", PDF contents, thumbnails, settings), `NovelPageDownloadJob.swift` | `novels/reader` using `pdfrx` | PDF viewer uses another engine: contents sheet, thumbnails and page-settings sheet need a check | M | no |
| M5 | Android `pref_novels_*` (17 keys: reader profiles, WPM, pace, keep screen on, volume keys, continuous) | `novels/reader/novel_reader_settings.dart` | Android's keys are not imported; the reader settings JSON (`pref_novels_reader_settings_v2`) must be mapped or users get default reader settings | M | soft (settings lost) |
| M6 | Android `MediaPreferences`: `pref_media_hidden_modes`, `pref_media_tv_filter`, `pref_media_status_categories`, `pref_media_search_history`, `pref_media_watch_extension_*`, `pref_media_origin_addon_*` | mode keys use iOS names | Per-title watch extension and origin add-on choices (`pref_media_watch_extension_<hash>`) are lost, so "Watching from" falls back to default | M | soft |
| M7 | Android `PlayerPreferences` (29 keys incl. `pref_player_auto_skip_op/ed/recap`, subtitle style, `pref_player_default_quality`, `_cellular`) | `player/player_settings.dart` | Flutter reads iOS names only; an Android user's player preferences reset | M | soft |
| M8 | Android `BrowseStylePreferences`: pinned/last-used sources (`browse_sources_pinned`, `_last_used`) and recent searches | `browse/browse_prefs.dart` | Pinned sources and recent searches are not migrated (check importer) | S | soft |

## 11. Android platform

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| X1 | `presentation-widget` (`UpdatesGridGlanceWidget`, `UpdatesGridCoverScreenGlanceWidget`, `LockedWidget`, Samsung metadata) | missing (no `AppWidgetProvider` in the manifest) | The Updates home-screen widgets disappear on update: placed widgets show "Can't load widget" or vanish | L | yes (a placed widget is lost) |
| X2 | `app/src/main/shortcuts.xml` (continue_reading, today, shiori_cards, show_library) | missing static `shortcuts.xml` (tracked in `PARITY_PLAN.md`) | Pinned shortcuts die; long-press shortcuts missing | S | yes (tracked) |
| X3 | Manifest: `REQUEST_INSTALL_PACKAGES`, `UPDATE_PACKAGES_WITHOUT_USER_ACTION`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, `ACCESS_WIFI_STATE`, `FOREGROUND_SERVICE_DATA_SYNC`, `ShizukuProvider`, `ExtensionInstallActivity`, `ExtensionInstallService`, `ExtensionInstallReceiver` | `AndroidManifest.xml` has only `QUERY_ALL_PACKAGES`, `REQUEST_DELETE_PACKAGES` | No APK extension installer (PackageInstaller / Shizuku), no battery-optimisation prompt, no wifi-state check for "download only on wifi" | L | yes if users rely on APK extensions (check `yorin_extensions` handles installs) |
| X4 | `com.samsung.android.support.REMOTE_ACTION` + `s_pen_actions.xml` (S Pen remote actions in the reader) | missing | No S Pen remote actions | S | no |
| X5 | `WebViewActivity` (in-app browser with cookies shared to sources), `TrackLoginActivity`, `NovelSiteLoginActivity`, `AccountLinkActivity` | `WebAuthCallbackActivity`, `webview_flutter` | Present for auth; check cookie sharing for Cloudflare on Android | S | soft |
| X6 | `LEANBACK_LAUNCHER`, `mihon/feature/tv` (4.3k lines: servers, manage sources, browse, title page, search) | `features/tv` + `design/tv` (2.3k) | TV exists; check manage sources, servers and the manga browse screens | M | no |
| X7 | Incognito notification channel, `CHANNEL_EXTENSIONS_UPDATE` | see N1 | - | - | - |

## 12. Sync

| # | Native | Flutter | What differs | Size | Blocks |
| --- | --- | --- | --- | --- | --- |
| Y1 | `Sync/SyncController.swift`, `SyncSchedule`, `SyncedSettings.swift`, `AppSyncExtras.swift`; `MangaData/Sync/*` (format 3, devices/<id>.json, covers, media, novels) | `data/account/folder/folder_sync.dart` (`Yorin Sync/rows/`) | Folder sync format 3 not read or written; settings and covers extras absent. Tracked in `PARITY_PLAN.md` | L | yes (tracked) |
| Y2 | Android `foldersync` (`folder_sync_*` prefs, SAF tree URI) | Dart folder channel | Android folder-sync keys (`folder_sync_tree_uri`, `folder_sync_folder_name`) are not read, so the sync folder must be re-picked | M | yes |

## Counts by area and size

Counted from the rows above (rows marked "-" are tracked elsewhere and not counted).

| Area | S | M | L | Total | Block update (hard) |
| --- | --- | --- | --- | --- | --- |
| 1 Friends | 4 | 6 | 2 | 12 | 0 |
| 2 Player | 1 | 2 | 1 | 4 | 0 (1 soft) |
| 3 Shell, iPad, platform | 2 | 2 | 1 | 5 | 1 (S5, conditional) |
| 4 Library, browse, sources | 2 | 4 | 0 | 6 | 1 (B5, partly) |
| 5 Reader | 4 | 2 | 1 | 7 | 0 |
| 6 Downloads | 1 | 2 | 2 | 5 | 1 (D4, tracked) |
| 7 Notifications | 1 | 1 | 0 | 2 | 0 |
| 8 Settings, Android screens | 6 | 3 | 0 | 9 | 1 (A2, licence) |
| 9 Trackers | 2 | 1 | 0 | 3 | 0 |
| 10 Media, novels | 3 | 4 | 0 | 7 | 0 |
| 11 Android platform | 3 | 1 | 2 | 6 | 3 (X1, X2, X3) |
| 12 Sync | 0 | 1 | 1 | 2 | 2 (Y1 tracked, Y2) |
| Total | 29 | 29 | 10 | 68 | 9 |

## Top 15

1. Y1 / Y2 folder sync format 3 and the Android folder keys (blocks; L).
2. D4 Android downloads and local source in the SAF folder (blocks; L; tracked).
3. X1 Android Updates home-screen widgets removed (blocks; L).
4. X3 Android APK extension install path: no PackageInstaller, Shizuku or install permissions (blocks if used; L).
5. D2 Android downloads are not a foreground service, no progress or actions (L).
6. P1 Player engine setting is cosmetic: no AVPlayer, HybridPlaybackEngine or audio-boost tap on iOS (L).
7. S1 / S2 iPad sidebar shell, adaptive layout and library split (L + M).
8. D1 iOS episode downloads stop when the app is suspended (no background URLSession; M).
9. F1 / F2 / F3 Cards: no 3D viewer, foil effects, pull reveal or card back renderer (L, L, M).
10. B6 / M5 / M6 / M7 Android preference sets (library, novels, media, player) are not imported, so settings reset (M each, soft).
11. A1 DoH, default user agent, verbose logging, header redaction on Android Advanced (M).
12. N1 Android notification actions and progress notifications (M).
13. R1 / R2 / R3 / R4 Android reader settings: vertical navigator, page pill, e-ink flash, landscape zoom, skip read, dual-page split, WebGPU viewer (M, S, M, L).
14. B1 Batch migration has no source selection, stop dialog or background task (M).
15. F6 / F7 Friends recaps history and detail, profile sections (M each).

Runner-ups: B3 novel browser transport (null provider), X2 static shortcuts (tracked), A2 licences page, B5 trusted extensions, T1 Comick tracker, A3 language picker, A4 crash and debug screens.

## Not a gap (checked)

iOS App Intents and Shortcuts (six, `ios/Runner/AppDelegate.swift:870-977`), Spotlight and Handoff (`SceneDelegate.swift`), Now Playing and remote commands, PiP, AirPlay button, Live Text (VisionKit), BG task ids and `UIBackgroundModes`, `NSUserActivityTypes`, `LSApplicationQueriesSchemes`, quick actions, Discord, the Android search / send / settings intents, `LEANBACK_LAUNCHER` aliases, launcher icon aliases, the CloudStream companion, Contributors, What's New showcases (3.9k lines against 3.2k), onboarding, reading lock, all trackers on iOS except the novel ones, Spotlight and Continue On.
