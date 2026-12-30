# iOS → Flutter port inventory

This inventory was made on 2026-12-15 from `apps/ios/App` and `apps/ios/Packages/MangaKit`, using `wc -l` line
counts. Each package below is one agent's work, in its own folder under `lib/`. The plan is in
`docs/flutter-rewrite.md`.

Things that do not exist on iOS, so there is nothing to port:
- WidgetKit widgets.
- A separate live-TV feature. The Stremio `tv` and `channel` catalog types live in `TVDiscoverModel`.

## Foundation (build first)

| Id | Folder | iOS sources | Contracts | Size |
| --- | --- | --- | --- | --- |
| F1 | `app/`, `design/`, `common/` | `AppModel*`, `TachiyomiApp`, `Shell/` (RootView, SidebarShell, Routes, DeepLinks, AppIntents, QuickActions, TitleBar, LaunchIntro, Security, SocialFeatures), `Common/`, `Theme/`, `Preferences/AppPreferences`, `WebView/` | none | L |
| F2 | `data/` | MangaKit `MangaData` (16.8k lines: AppDatabase plus extensions, Media, Novels, Backup, Cloud, Sync, Schema), `MangaCore` (2.4k), `MangaSync` | backup, sync, stremio (fixture export), novels | XL |
| F3 | `sources/` | `ExtensionRuntime` (JS), `AixRuntime` (WASM), `SourceRuntime` (HTTP, rate limit, challenge, LocalExtensions, Suwayomi, Yorin Server), `MediaRuntime`, `NovelRuntime` | sources, extension-host, suwayomi, yorin-server, nuvio, skystream, hls, novels | XL |
| F4 | `domain/media/` | `MediaCore` (13k lines: StreamRanker/Picker, SkipLogic, AniSkip, subtitles, HLS, EpisodeMapper, AnimeDetect/Match/Seasons, WatchProgress, PlayButton, UnifiedSearch, the Stremio, TorBox, Jellyfin, Shares and Nuvio clients, OpenSubtitles, StremioImport) | logic-cases, aniskip, anizip, anime-detect, anime-match, anilist-seasons, opensubtitles, subtitles, hls, stremio*, torbox, jellyfin, webdav, nuvio, skystream | XL |
| F5 | `domain/novels/` | `NovelCore` (EPUB, OPDS, Gutenberg, Hardcover, details parser, PDF, page state) | novels | L |
| F6 | `data/account/` | `YorinAccount` (Supabase API, session, CloudSyncEngine, realtime, ContinueOn, NowPlaying, Setup) | sync, logic-cases continueOn, backup repo restore | L |

## Features

| Id | Folder | Main iOS sources | Depends on | Size |
| --- | --- | --- | --- | --- |
| P1 | `features/library/` | `Library/` (6.2k lines), `Media/MediaMode*`, `MediaModeChip`, `MediaLibrary*`, `Novels/NovelLibraryView` | F1, F2 | XL |
| P2 | `features/recents/` | `Recents/`, LibraryUpdater and its preview/rules/notifications, MediaRecents/Updates/Upcoming | F2–F4 | L |
| P3 | `features/browse/` | `Browse/Modern/`, BrowseView, BrowseSource*, FilterSheet, `Sources/BrowseSourcesView` | F2, F3 | L |
| P4 | `features/sources/` | `Sources/` (the add sheet, settings page, repositories, install queue), ManageSources, Extensions, SourceHealth, migration (single and batch), `LocalExtensions/`, `Local/` | F3 | XL |
| P5 | `features/search/` | `Search/UnifiedSearchView`, GlobalSearch*, SearchScope | F3, F4 | M |
| P6 | `features/details/` | `Manga/` (details, header, chapter list, edit, covers, recommendations), `Share/` | F2, F3 | L |
| P7 | `features/reader/` | `Reader/` (11k lines: viewers, webtoon strip, zoom, panels, spreads, settings, filters, overlays, auto-scroll, sleep timer, bookmarks, capture) | F2, F3, P8 | XL |
| P8 | `features/downloads/` | `Downloads/`, `MediaDownloads/` (HLS) | F3, F4 | L |
| P9 | `features/tracking/` | `Tracking/` (AniList, MAL, Kitsu, MangaUpdates, Hardcover, Shikimori, Bangumi, Komga, Kavita, Suwayomi, Hikka, MangaBaka, Simkl, Trakt), novel trackers | F2 | XL |
| P10 | `features/media_tracking/` | `MediaTracking/` (including TV: Simkl, Trakt) | P9, F4 | L |
| P11 | `features/backup/` | BackupSettings, AutomaticBackups, PaperbackRestore | F2 | M |
| P12 | `features/account/` | `Account/` (settings, QR sign-in, Setup, ContinueOn, recommendations), `Sync/` (Handoff, folder sync) | F6 | XL |
| P13 | `features/player/` | `Player/` (10k lines: model, engines, controls, subtitles, tracks, sub/dub, binge, skip, PiP, sleep timer, loopback proxy) | F4 | XL |
| P14 | `features/media_show/` | `Media/Discover/` (AniList catalog, schedule, onboarding), TVDiscover, MediaDetail and Show*, `MediaShow/` (TMDB) | F4 | XL |
| P15 | `features/media_sources/` | stream picker (MediaSourcePicker, StremioStreamPicker, StreamLookup), MediaExtensions, SourcesHub | F3, F4, P13 | L |
| P16 | `features/stremio/` | Stremio add-ons, hub, detail, anime, `StremioImport/` | F4 | L |
| P17 | `features/media_providers/` | Nuvio and SkyStream plugins, TorBox, torrent (TorrentCore is native) | F3, F4 | M |
| P18 | `features/servers/` | Jellyfin, Shares (SMB and WebDAV), LibraryServers, Suwayomi, `YorinServer/` | F3 | L |
| P19 | `features/novels/` | `Novels/` (17k lines). a) sources, browse and details; b) reader, TTS and PDF; c) Books, OPDS and Gutenberg | F3, F5, P9 | XL |
| P20 | `features/habits/` | `Personal/` (Binge queue, top lists), `Habits/`, `Recaps/`, stats and insights | F2 | L |
| P21 | `features/settings/` | the remaining `Settings/` pages, `Updater/` | F1 | L |
| P22 | `features/onboarding/` | `Onboarding/`, `WhatsNew/` | F1 | M |
| P23 | `social/` (Friends flavor) | `Friends/` (22k lines: Arena, Cards, Suggestions, client) | F6 | XL |
| P24 | not ported | `TV/`, tvOS stays native | | |

Order:
1. F1 and F2.
2. F3–F6 in parallel.
3. P1–P8, P12 and P13.
4. The rest.

Each logic package ports its contract tests along with it.
