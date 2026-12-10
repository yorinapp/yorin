# Yorin for Apple TV (tvOS)

A native tvOS app: the 10-foot Yorin that Android TV already has (`mihon/feature/tv`), built from the iOS code and
MangaKit. Status: **approved by the maintainer 2026-12-08** (NEXUS task "Apple TV app"): distribution (a) unsigned
`Yorin-tvOS.ipa` signed by the user (Sideloadly/Xcode), bundle ID `app.yorin.tv` plain only, manga in v1 (widened 2026-12-08),
account optional.

## Behaviour

1. **v1 is video first**: Anime and Movies & TV. Manga reading comes in v1.1 (see Open questions): a remote is a
   poor page-turner and the Android TV manga screens are browse-first too.
2. **Sections** (side menu, same order as Android TV's `TvSection`): Home (continue watching, then discover rows),
   Search, Library, Anime, Movies & TV, Sources, Settings. Manga joins in v1.1.
3. **Getting your data onto the TV**, both optional, offered on first launch:
   - **Sign in with your phone**: the TV shows the `yorin://login?code=` QR (`ShowLoginCodeView`, device platform
     `tv` already exists in `YorinAccount`); cloud sync then keeps library and progress in step with the iPhone.
   - **Receive from iPhone**: the TV shows a transfer code and the existing iPhone *Settings › Send to TV* sends the
     library, tracker logins and add-ons over the local network (`TVTransferInvite`, the same receiver as Android TV).
4. **Storage is purgeable on tvOS** (Apple: only ~500 KB of `UserDefaults` is persistent; everything else may be
   purged). So the TV is a thin client: the GRDB library sits in Caches and is rebuilt from cloud sync if purged;
   settings stay in `UserDefaults`, tokens in the Keychain. No downloads on TV. Without an account, a purge loses the
   library and the app says so on the next launch, with "Receive from iPhone" one click away.
5. **Playback**: the iOS player stack (AVPlayer first, MPV for MKV/ASS when MPVKit has a tvOS slice), the calmer
   stream picker (`docs/stream-picker.md`, TV variant), resume, next episode, scrobbling (`TVScrobbleHooks`).
   Siri Remote: click = play/pause, swipe/left-right = ±10 s, long press = scrub, Menu = back, play/pause on title
   page = Play.
6. **Not on tvOS, and what happens instead**:
   - **WKWebView** (Cloudflare challenges, web logins, WebView-backed sources via `WebViewRunner`): sources that need
     it are marked "Needs a phone" and hidden from Play; tracker logins arrive via sign-in or Send to TV.
   - **Document picker / folder sync** (`MangaSync.SyncFolder` uses a user-picked iCloud Drive folder): not on TV;
     cloud sync replaces it.
   - **VisionKit scanner, Handoff UI, Spotlight, App Intents, widgets**: dropped from the TV target.
   - **Torrent streaming** (`TorrentCore` has no tvOS slice) and SMB: out of v1.

## Layout

From `yorin:ui-ux`, matching the dark Yorin TV look of Android TV but native to tvOS:

```
┌──────────────────────────────────────────────────────────────┐  60 pt overscan-safe margins
│ ◉ Home     Continue watching                                  │
│ ⌕ Search   [▣▣▣▣] [▣▣▣▣] [▣▣▣▣] [▣▣▣▣] →     posters 2:3, lift  │
│ ▤ Library  Trending anime                                     │  + parallax on focus
│ ▶ Anime    [▣▣▣▣] [▣▣▣▣] [▣▣▣▣] [▣▣▣▣] →                       │
│ ◫ Movies   …                                                  │
│ ⌗ Sources                                                     │
│ ⚙ Settings                                                    │
└──────────────────────────────────────────────────────────────┘
```

- Side menu that collapses to icons when focus moves into content (`TabView` with `.sidebarAdaptable` on tvOS 18,
  a custom `FocusState` rail on 17). Each mode keeps its accent colour.
- Cards use `.buttonStyle(.card)` (system lift, parallax, shadow); rows are `ScrollView(.horizontal)` +
  `LazyHStack` with `.focusSection()`; focus is restored per row when coming back.
- Title page: backdrop, Play / Resume as the default focus, seasons as a focusable row, episodes below.
- Every screen has loading, empty, error and offline states; `yorin:ui-ux` writes the focus order per screen.
- **Top Shelf** extension: Continue watching (v1, last step).

## Logic

No new rules: ranking, matching, sync merge and the stream picker are already in MangaKit and pinned by
`contracts/fixtures`. The TV target must pass the same MangaKit tests built for tvOS (CI runs `swift test` for the
tvOS simulator destination, or `xcodebuild test` on the package).

**Performance** (target 60 fps scrolling rows on Apple TV HD and 4K):
- One poster pipeline: ImageIO thumbnail decode (`kCGImageSourceThumbnailMaxPixelSize` at the card's pixel size)
  off the main actor, memory `NSCache` plus a purgeable disk cache in Caches; prefetch the next 6 cards of a row.
- Lazy stacks only; no `GeometryReader` per card; no blur materials inside scrolling rows.
- Checked with Instruments (Animation Hitches) on the simulator and, if available, a device.

## Data, backup, sync

- No schema change, no new backup fields, no new sync rows: the TV uses the existing DB, Yorin cloud sync
  (`YorinAccount.CloudSyncEngine`) and the Send-to-TV payload. `contracts/` is untouched.
- MangaKit `Package.swift` gains `.tvOS(.v17)`. `AixRuntime` (WasmKit, manga only) is linked from step 7, for Aidoku sources.

## Code sharing and identifiers

- New XcodeGen target `YorinTV` in `apps/ios/project.yml`, platform tvOS, deployment target 17.0, sources
  `App/TV` (TV screens) plus the shared, UIKit-free parts of `App` (models, `AppModel`, media and player logic),
  picked by explicit paths; iOS-only files stay out by path, `#if os(tvOS)` only where a shared file needs it.
- **Bundle ID `app.yorin.tv`, plain only** (no Friends target). Never changes once shipped (YOR-7).
- Release asset `Yorin-tvOS.ipa`; must pass `apps/ios/scripts/leak-guard.sh` like `Yorin.ipa`.

## Parity

- Apple TV is iOS-family only; Android TV already exists, desktop has no TV app.
- `docs/PARITY.md`, "TV app" row: iOS `✅ App/TV (tvOS, video; manga in v1.1)`.
- Website: the task names `apps/web/src/lib/features.ts`, which does not exist; the platform list lives in
  `apps/web/src/routes/+page.svelte` (`operatingSystem`, hero copy, the Android TV FAQ). Add "Apple TV" there and an
  Apple TV FAQ entry on installing.

## Android TV parity (maintainer, 2026-12-08: "fully functional, just like the Android TV one")

This widens v1: manga is now in, and the TV gets the same features as `mihon/feature/tv`. The work goes on until
every row is ✅. Android TV reuses the phone's Sources and Settings screens (`TvPhonePage`). On tvOS they are
native, because there is no WebView.

| Android TV feature (file) | Apple TV |
| --- | --- |
| Side menu, Home, Anime, Movies & TV pages with hero and rows (Featured, Trending, This season, Popular, Top rated, Your anime/shows, Recommended) (`TvRootScreen`, `TvPages`) | ✅ |
| Continue watching with Open page / Remove (`TvPages`) | ✅ (long press: Open page, Remove) |
| Search with scopes and recents (`TvSearch`) | ✅ (+ Manga scope) |
| Library: All / Add-ons filters, In library, Continue watching (`TvLibrary`) | ✅ step 4 |
| Title page: Play/Resume, Watch from, all sources / switching, Choose another match, Where to watch, Move to Anime, Trailer, Episodes, Seasons, Cast (`TvTitlePage`) | ✅ step 5 (Cast not shown) |
| Stream picker: Best match, Play best, Continue with, per-server lanes, Stremio links, YouTube trailer (`TvSourcesPicker`) | ✅ step 5 (760 pt panel, provider groups, timeouts, Retry) |
| Player: resume, next episode, subtitles, audio, scrobbling | ✅ step 5: AVPlayer + MPV (MKV/ASS), resume, progress every 10 s, failover, next-episode card; skip intro not yet |
| Media servers (Jellyfin and others): Your servers, Add server (`TvServers`) | ✅ step 6: Jellyfin and Emby (no SMB: no tvOS build) |
| Sources: install and manage media extensions and Stremio add-ons (`MediaExtensionsScreen`) | ✅ step 6 (native; repos by URL or from the phone) |
| Settings: full settings, trackers, account (`SettingsScreen`) | ✅ step 6: Simkl signs in with a code on the TV; AniList, MyAnimeList, Kitsu and Trakt use the login sent from the iPhone (Trakt's device flow needs a client secret the apps don't ship) |
| Manga: Your manga, Browse sources, manga browse and reading (`TvPages.TvMangaPage`, `TvMangaBrowseScreen`) | ✅ step 7: Manga section (Continue reading, Your manga grid), Browse sources (installed JS and Aidoku sources: Popular, Latest, search; repositories typed on the TV), title page with chapters, a reader for the Siri Remote (paged RTL/LTR/vertical, long strip with Up and Down, ImageIO downsampling, progress and history in the shared tables, tracker updates on chapter finish), Manga scope in Search, default reading direction in Settings. Android TV's reader is the phone's; the TV reader is its own and smaller |
| Receive from phone (`feature/transfer`) | ✅ step 3; all payload parts imported in step 6 |

## Status and handoff (2026-12-09)

Steps 1–5 and 7 of the parity table are on `main` (branch `ios/apple-tv`, pushed 2026-12-09 as `519aaf421..2845cfcaf`).
Target `YorinTV` (`apps/ios/App/TV`, plain only, `app.yorin.tv`); the iOS targets exclude `App/TV`. The YorinTV and
plain Yorin builds pass and leak-guard is clean on both. A medium code review ran, and all its findings are fixed.
DEBUG launch args (`-tvSeed`, `-tvSection`, `-tvTitle`, `-tvPlayFixture`, `-tvOpenPicker`, manga `-tvSection manga-*`; see
`App/TV/TVSeed.swift`) show every screen with made-up data on the simulator, which cannot press remote buttons.

Left, in order. Each is a separate piece of work:

1. **App icon and Top Shelf.** The home screen shows a blank icon. Add a tvOS App Icon & Top Shelf image set
   (layered icon 400×240 @1x/2x, App Store 1280×768, Top Shelf wide 2320×720 / 4640×1440) to
   `App/TV/Assets.xcassets` from `brand/press-kit`. Optionally add a Top Shelf extension with Continue watching (plan step 7).
2. **CI and release (task checklist 2 and 7).**
   - Build `YorinTV` Release in `.github/workflows/release-ios.yml` as an unsigned `Yorin-tvOS.ipa` next to the
     iOS IPAs, with leak-guard on it. It needs MPVKit and no TorrentCore.
   - Add the steps to `docs/RELEASING-IOS.md`, including sideloading with Sideloadly/Xcode.
   - `SHIORI_UPDATE_ASSET` is already `Yorin-tvOS.ipa`.
3. **Website and parity (YOR-14, checklist 6).**
   - Put Apple TV in `apps/web/src/routes/+page.svelte` (operatingSystem, the platform list, an FAQ entry on sideloading).
   - `docs/PARITY.md`: drop "not yet in CI or released" from the TV row once item 2 ships.
   - Run `yorin:public-safety-check` first.
4. **Sync with the iPhone (checklist 5), never tested end to end.**
   - Test Receive from iPhone (iPhone Settings › Send to TV → TV Settings › Receive from iPhone) with a real phone on the same network.
   - Test account sign-in by QR. It needs `Account.local.xcconfig` in the build, so it is disabled without it.
   - Check that progress made on the TV shows on the phone.
   - Known gap: `AccountPlatform.tv.title` says "Android TV", so the phone's device list names an Apple TV that way.
5. **Real playback and flows.** Compiled, but never run against real services:
   - playing with the user's sources and add-ons;
   - Jellyfin/Emby playback with progress reports;
   - Simkl PIN sign-in;
   - tracker updates after an episode or chapter;
   - source/repo install;
   - manga progress and history writes;
   - the single subtitle button in the AVPlayer transport bar (`allowedSubtitleOptionLanguages = []`);
   - the MPV overlay with an MKV stream;
   - all remote input (focus moves, long press, Menu/Back), checked by hand in DeviceHub or on a device.
6. **Smooth scrolling (checklist 4).** An Instruments hitch pass on the Home poster rows and the Library grid
   (simulator, and a device if possible). The poster pipeline is in `App/TV/Images`.
7. **Smaller gaps.**
   - Skip intro in the player.
   - The reader's end-of-chapter card, and the empty, loading and error states of the manga screens (never screenshotted).
   - Secret add-on URLs are stored plain in the TV database (on iOS they are too; check).
   - Ask mode is forced to Always on the TV.
   - Cast row on the title page.
   - `-tvSection` sometimes lands on Home when the simulator backgrounds the app right after launch (host load, not a crash).
   - Clean up the build caches when done (`~/Library/Developer/Xcode/DerivedData/Tachiyomi-*` for this worktree).

## Plan

| # | Step | Agent (model) | Check |
| --- | --- | --- | --- |
| 1 | This doc approved; open questions answered | main | user |
| 2 | MangaKit builds for tvOS (`.tvOS(.v17)`, guard WebKit/UIKit uses) | `yorin:ios-dev` (sonnet) | `swift build` + tests for tvOS sim |
| 3 | `YorinTV` target shell: side menu, account QR sign-in, cloud sync, Send-to-TV receiver | `yorin:ios-dev` | `just build-ios`, leak-guard |
| 4 | Screens: Home, Search, Library, Anime, Movies & TV, title page (`yorin:ui-ux` first) | main (ui-ux) → `yorin:ios-dev` | "Yorin TV Test" sim screenshots |
| 5 | Player, stream picker, scrobbling on the remote | `yorin:ios-dev` | sim playback of `PlayerFixtures` |
| 6 | Poster pipeline and hitch pass | `yorin:ios-dev` | Instruments, sim (+ device) |
| 7 | Top Shelf extension | `yorin:ios-dev` | sim |
| 8 | CI: tvOS build in `release-ios.yml`, `Yorin-tvOS.ipa`; `docs/RELEASING-IOS.md` steps | `yorin:release-prep` | dry run, leak-guard |
| 9 | Parity row and website platform list | main / `yorin:web-dev` (haiku) | `just web-check` |

Steps 2→3→4 are serial (one iOS build at a time); 8 and 9 can run alongside 6–7.

## Out of scope (v1)

Downloads, torrent streaming, SMB, WebView-backed sources and web logins, Friends, iPhone
"remote control" features, App Store submission.

## Decisions (open questions answered 2026-12-08, all as recommended)

1. **Distribution.** SideStore does not run on tvOS. Options: (a) unsigned `Yorin-tvOS.ipa` that users sign with
   Sideloadly or Xcode on a free Apple ID — expires every 7 days; (b) a paid developer account and a public
   TestFlight link — 90-day builds, auto-update, but Apple's beta review; (c) App Store — extension-based streaming is
   unlikely to pass. **Recommendation: (a) for v1, documented step by step; decide (b) separately.**
2. **Bundle ID.** `app.yorin.tv` (separate app) or `app.yorin.ios` as a universal app. Universal only matters for
   App Store/TestFlight purchases and would tie TV builds to the iOS IPA. **Recommendation: `app.yorin.tv`.**
3. **Manga in v1?** **Recommendation: v1.1**, after video ships; the reader needs its own remote paging design.
4. **Account required?** **Recommendation: optional**, as on Android TV, with the purge warning in Behaviour 4.

## Sources

- Apple tvOS storage limits (archived App Programming Guide for tvOS; developer forums thread 16967).
- mpvkit/MPVKit README: tvOS is a build platform; check that 1.1.0's binaries include tvOS slices.
- SideStore README (iOS only); Sideloadly lists Apple TV (free ID, 7-day signing).
- Android TV reference: `apps/android/.../mihon/feature/tv/TvRootScreen.kt` (`TvSection`).
