# Design reference: the native iPhone app

Screenshots of today's native iOS Yorin (the plain `Yorin` target, Debug, `apps/ios` at commit fe6102b51), for
comparing the Flutter rewrite screen by screen. Everything shown comes from the app's own debug-only demo seeds
(`-uitest-*` launch arguments): generated covers, the Pepper&Carrot demo sources (David Revoy, CC BY 4.0), the bundled
"Shiori Demo" anime source and the player's bundled test clips. No personal data, no backup restored, no third-party
extension installed.

## Setup

| | |
|---|---|
| Simulator | the shared "Yorin Test": iPhone 17 Pro, iOS 27.0 runtime (24A5390f) |
| Resolution | captured at 1206x2622, stored at half size, 1311 px tall (`sips -Z 1311`), full screen including the status bar |
| Status bar | `simctl status_bar override`: 9:41, Wi-Fi 3 bars, cellular 4 bars, battery 100 % charged |
| Appearance | `simctl ui appearance light` / `dark`; app theme left at its default (Follow system, "White") |
| Launch | every scenario starts clean: `-uitest-reset -skip-notification-prompt -onboarding_completed YES` plus its seed |

Files: `ios/<screen>-light.png` and `ios/<screen>-dark.png`.

## How to retake

1. Build and install the native app (only the plain scheme):
   `cd apps/ios && xcodegen generate && xcodebuild build -project Tachiyomi.xcodeproj -scheme Yorin -configuration Debug -destination 'platform=iOS Simulator,name=Yorin Test'`
   (a worktree needs `TorrentCore/build/YorinTorrent.xcframework`: `scripts/build-torrent-core.sh sim`, or a link to
   the main checkout's), then `apps/flutter/tool/screenshot_ios.sh install <DerivedData>/Debug-iphonesimulator/Yorin.app`.
2. `apps/flutter/design-reference/ios-driver/run.sh both` (or `light` / `dark`, plus
   `-only-testing:Shots/ReferenceShots/<test>`). `ios-driver` is a stand-alone XCUITest project (XcodeGen) that drives
   the installed app by bundle id (`SHOT_APP`, default `app.yorin.ios`) and never builds or links the app itself;
   `SHOT_DUMP=<folder>` also writes each screen's accessibility tree.
3. For the Flutter app: `apps/flutter/tool/screenshot_ios.sh capture <Runner.app> <screen> light|dark -- <launch args>`
   uses the same simulator, status bar and appearance; it writes to `design-reference/flutter-ios/` by default
   (`SHOT_DIR` to change). `setup`, `install`, `launch`, `shot` and `shutdown` are there for screens reached by hand.

4. Without a simulator: the parity harness (`test/parity/parity_harness.dart`) renders a Flutter screen in a widget
   test at the same frame (402x874 at 3x, insets 62/34, SF Pro from this Mac, the Flutter glass tab bar on tab
   roots) and writes `flutter-ios/<screen>-light|dark.png`; copy `test/parity/library_capture_test.dart`.

All simctl and xcodebuild calls go through the build slot (`.git/yorin-build-slot ios`).

## Screens

| File (`ios/…-light/-dark.png`) | Screen | How it was reached (test in `ios-driver/Shots/ReferenceShots.swift`) |
|---|---|---|
| `library-manga` | Library tab, Manga mode: Continue reading row, categories as sections | `-uitest-libnav-seed -uitest-browse` (test1Manga), Library tab |
| `mode-switch` | The mode chip's menu open: Manga / Anime / Movies & TV, Manage modes… | tap the "Mode, Manga" chip on Library |
| `recents` | Recents tab | tab bar |
| `browse` | Browse tab, Manga: sources list (Last used, Pinned, Our sources) | the Browse seed opens it |
| `browse-source` | A source's listing (Pepper&Carrot FR, the "Last used" one): cover grid | tap the source on Browse |
| `manga-details` | A manga's page (The Potion Contest) from that listing | tap the first cover |
| `search` | Search tab: scope capsules (All · Manga · Anime · Movies & TV), "All enabled sources" | tab bar |
| `settings` | Settings tab root | tab bar |
| `settings-appearance` | Settings › Appearance: mode segment and theme picker | tap the row |
| `settings-library` | Settings › Library | tap the row |
| `settings-reader` | Settings › Reader | tap the row |
| `settings-backup` | Settings › Backup and restore | tap the row (scrolled to it) |
| `settings-sources` | Settings › Sources: per-type sections (Manga / Anime / Movies & TV), repositories, add-ons | tap the row |
| `settings-modes` | Settings › Modes: a toggle per mode, per-mode settings links | tap the row |
| `library-anime` | Library in Anime mode: Continue watching, status chips, poster grid | `-uitest-media` (test2Anime) |
| `browse-anime` | Browse in Anime mode: Discover / Sources segment, Sources | same launch, Browse tab |
| `anime-details` | An anime's page (Frieren) with Episodes / Cast / Relations / Details tabs | `-uitest-media-detail` (test3AnimeDetail) |
| `browse-moviestv` | Browse in Movies & TV mode: add-ons list | `-uitest-tv` (test4MoviesTV) |
| `library-moviestv` | Library in Movies & TV mode: empty state | same launch, Library tab |
| `library-novels` | Library in Books (Novels) mode | `-uitest-novels -uitest-novels-seed -uitest-novels-tab library` (test5Novels) |
| `reader-webtoon` | Reader, long strip, chrome hidden | `-uitest-strip-seed` (test6ReaderWebtoon) |
| `reader-webtoon-menu` | Reader, long strip, menu shown | tap the middle of the page |
| `reader-paged` | Reader, paged (left to right), chrome hidden | `-uitest-strip-seed -uitest-paged` (test7ReaderPaged) |
| `reader-paged-menu` | Reader, paged, menu shown | tap the middle |
| `manga-details-local` | A local-source manga's page (no cover), reached back from the reader | the reader's back button |
| `player` | Video player on the bundled local MP4 (portrait: video on top, actions, episodes) | `-uitest-player` (test8Player) |
| `player-controls` | Player with its on-video controls shown | tap the video |

## Not captured, and why

- **Movies & TV library with titles**: there is no iPhone seed for a Movies & TV library (`-tvSeed` is the Apple TV
  app's), so `library-moviestv` is the empty state. Browse › Discover (Movies & TV) needs live catalog data and is
  not included.
- **Library with a restored backup**: not needed, the library seed covers it; restoring needs the document picker,
  which no launch argument reaches.
- **The reader's pages** are the seed's generated test pages (coloured bars labelled "1-1"), not real manga art: the
  seed is offline and synthetic. The paged reader shows a tall test page fitted to the screen.
- **Friends / account screens**: not in the plain build.
- **iPad layout** (sidebar shell): out of scope; iPhone only.
- **Dark reader and player**: the reader and the player keep their own dark chrome, so `reader-*-dark` and
  `player*-dark` look (almost) the same as the light ones; only the status bar and surrounding sheets differ.
- **Settings › Appearance** shows the light theme grid first; the dark themes are further down and not scrolled to.
- The shared simulator is also used by other sessions, which install their own `app.yorin.ios` builds: reinstall
  this build right before a run (`simctl install` in the same build-slot call) and check that no "What's new" sheet,
  home screen or other app shows up in the shots.
