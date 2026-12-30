# Flutter rewrite of the iOS and Android/TV apps

Plan for replacing `apps/ios` and `apps/android` with one Flutter codebase in `apps/flutter`. Written 2026-12-15; it lives on
`main` (public since 2026-12-29). Desktop stays Tauri (`apps/desktop`) and the website stays SvelteKit.

**Status:** Phase 0 (this document) and the start of Phase 1. Nothing ships from `apps/flutter` until Phase 4; the
native apps remain the released apps until then, and YOR-8 (iOS is the reference) still holds for them.

**Decided by the maintainer (2026-12-15):**
- One Flutter codebase for iPhone/iPad, Android phones and tablets, and Android TV.
- The app keeps **today's iPhone look exactly** (clean and simple), and Android uses the same look. On Android it
  is not Material-styled. Android-native behaviour stays: the back gesture, D-pad focus, the share sheet and
  notifications.
- The switch must be seamless for iPhone users and close to seamless for Android users. Only small polish is
  allowed; no redesigns.
- **One option on top of the iOS look:** a drop-down mode switch.
  - It is a Settings › Appearance option, off by default, and the default stays the iOS mode switch.
  - When it is on, Manga, Anime and Novels drop down from the Library title in the top bar.
  - The idea comes from Zangetsu; we write our own code.
- The tokens come from `AppTheme.swift`, `Brand.swift` and `TVTheme.swift` (`lib/design/tokens.dart`).
- **Every screen is checked side by side** with a screenshot of the current native iPhone app:
  - light and dark, on the "Yorin Test" simulator;
  - the references are in `apps/flutter/design-reference/ios/`;
  - `apps/flutter/tool/screenshot_ios.sh` takes the Flutter screenshot the same way.
- **The iPhone tab bar is native** (`packages/yorin_native_chrome`) if Flutter's `CupertinoTabBar` cannot match
  the iOS 26 Liquid Glass bar. Android keeps the Flutter bar in the same style.
- The native iPhone screens are the spec, so 1:1 ports need no new canvas boards (YOR-15 exemption: "specified
  exactly"). Any real redesign still gets boards.
- Zangetsu (Spyou/Zangetsu, GPL-3.0) is studied for ideas only. No code is copied from it (section 10).

## 1. Goals and non-goals

**Goals**
- Parity with today's iOS app first, then with Android's extras (`docs/PARITY.md`):
  - Library, Recents and History.
  - The manga reader.
  - Browse and sources.
  - Media: anime, shows and movies, Stremio, CloudStream.
  - Novels.
  - Downloads.
  - Trackers.
  - Backup and sync.
  - The player.
  - Settings.
- The same data everywhere: the same SQLite schema as iOS and desktop, the same `.tachibk`, and the same sync
  contract. A user's data survives the switch on both platforms without them doing anything.
- One UI and one logic layer. Platform code only where Flutter cannot reach: extension runtimes, a few player and
  OS hooks, and data migration.
- Contracts stay the safety net: `contracts/fixtures` gets a fourth reader, the Dart tests.

**Non-goals**
- Desktop. It stays Tauri and keeps sharing formats and fixtures, not code.
- tvOS. `YorinTV` (`app.yorin.tv`) stays native SwiftUI. Flutter has no supported tvOS embedder; see section 6.
- Copying Mihon's Material UI.

## 2. Architecture

```
apps/flutter/
  pubspec.yaml            one app package; Friends is a build-time flag (section 7)
  lib/
    main.dart             bootstrap: ProviderScope, migrations, then YorinApp
    app/                  YorinApp, router (go_router), shell (tab bar / TV side rail)
    design/               tokens (colours, type, spacing, radii), YorinTheme, iOS-style widgets
    data/                 db (sqlite3 + migrator), repositories, backup codec, sync
    domain/               plain Dart models and use cases, no Flutter imports
    sources/              SourceHost interface; JS (QuickJS), Mihon/Aniyomi plugin, Stremio, ...
    features/<screen>/    library, recents, browse, search, details, reader, player, settings, ...
    social/               Friends only; reached through SocialFeatures (section 7)
  packages/
    yorin_extensions/     federated plugin: Kotlin host on Android, Zero JVM host on iOS
  assets/migrations/      copied by a script from apps/desktop/crates/yorin-db/migrations (never edited)
  test/                   unit + golden tests; fixture tests read ../../contracts/fixtures
  integration_test/
```

| Concern | Choice | Why |
| --- | --- | --- |
| State and DI | Riverpod 3 (`flutter_riverpod`), no code-gen at first | Testable, scoped overrides for Friends/plain and tests. Zangetsu's `get_it` service-locator calls inside widgets are the pattern to avoid. |
| Routing | `go_router`, `StatefulShellRoute` for the tabs | Per-tab back stacks like iOS `NavigationStack`, deep links for `yorin://login` and `yorin://auth-callback`. |
| Database | `sqlite3` + `sqlite3_flutter_libs` with a small hand-written migrator; typed queries in repositories (drift later only if it pays off) | Must open the iOS file as-is and apply GRDB-named migrations (section 3). |
| HTTP | `dio` behind one `HttpClient` wrapper with a cookie jar and the network guard from `docs/media-runtime.md` | Headers, cookies and Cloudflare cookies shared with the extension hosts. |
| Images | `extended_image` or `cached_network_image` with headers, disk cache, decode at display size | The reader needs per-source headers and memory-bounded decoding. |
| Player | `media_kit` (libmpv) on every platform | Section 4. |
| JS sources | `flutter_js` (QuickJS) running the existing `shiori-extensions` sources and media prelude | Same sources as iOS's JavaScriptCore runtime, on both platforms. |
| Look | Cupertino widgets plus our own `design/` components, iOS look everywhere | The maintainer's choice (decided above). |

**Rules for the codebase**
- Files stay under about 600 lines. Zangetsu's reader is one 4,800-line file and its `main.dart` is 1,260 lines;
  we avoid that.
- `domain/` and `data/` have no Flutter imports, so `dart test` runs them without a device.
- Every shared behaviour (merge rules, matching, backup) gets a fixture test against `contracts/fixtures` before it
  is wired to UI.

## 3. Data: same schema, same backup format

### Database

- **The canonical schema is the iOS GRDB migrator.** `just desktop-export-schema` already exports it to
  `apps/desktop/crates/yorin-db/migrations/001…016_*.sql` and `schema.snapshot`.
  - Desktop (`yorin-db/src/lib.rs`) applies those files and records them in GRDB's own `grdb_migrations` table, so
    one database file moves between apps.
  - Flutter does exactly the same, in Dart. `tool/sync_migrations.dart` copies the files into
    `apps/flutter/assets/migrations/`, and a test compares the schema against `schema.snapshot`.
  - Flutter-only migrations, if ever needed, use the `flutter-v9xx` id range, like desktop's v900+. We should avoid
    them.
- **The file is `tachiyomi.sqlite` in Application Support** on both platforms (`getApplicationSupportDirectory()`).
  - On iOS this is the same folder that `AppDatabase.swift` uses today, so the file opens in place. WAL stays on.
- **Android has a different schema.** Today it uses Mihon's SQLDelight schema in four files:
  - `databases/tachiyomi.db` (schema 21)
  - `media.db`
  - `novel.db`
  - `account.db`

  The first Flutter launch on Android runs a **one-time importer** (section 8) into the canonical schema. Converting
  table by table loses nothing that the backup format does not also lose. Where Android has extra rows, for example
  `excluded_scanlator` and `extension_store`, they map to the sync tables or to settings.
- **Settings:**
  - iOS keeps them in `UserDefaults` (`AppPreferences`) and Android in SharedPreferences/DataStore.
  - Flutter stores them in one `settings` key-value store, through `shared_preferences` with a `yorin.` prefix.
  - The importer reads the old keys once, through the platform plugin, because `shared_preferences` only sees
    `flutter.`-prefixed keys.
  - The setting keys and their meaning follow `ShioriExtras.settings` (backup field 7700.5), which is already shared
    across platforms.
- **Secrets** (the account session, `media.settings`, `friends-league`):
  - iOS: Keychain, through `flutter_secure_storage` with the **same service names**.
  - Android: the existing encrypted storage. The importer reads it once and writes it into `flutter_secure_storage`.

### Backup (`.tachibk`)

- The backup is gzipped protobuf in kotlinx-ProtoBuf layout (`docs/media-backup-format.md`).
- There is no `.proto` file; the schema lives in code (`Backup.kt`, `Backup.swift`, `BackupShioriExtras.swift`). The
  rewrite adds `contracts/backup/backup.proto` as a description of those three, and generates the Dart codec from it
  with `protoc_plugin`.
  - `contracts/` has no folders other than `fixtures` today. The maintainer approves adding this folder before
    Phase 2.
  - The fallback is a hand-written Dart codec.
- Field numbers stay exactly as they are:
  - Mihon: 1, 2, 100 (read only), 101 and 106.
  - Aniyomi: 500–503.
  - Yorin: 7700–7705.
- `ShioriExtras.appId` stays `shiori-ios` on iOS and `shiori-android` on Android. Readers branch on it, so a new
  value would be a contract change (YOR-5).
- Done means: the Dart codec reads every `contracts/fixtures/backup/*.tachibk`, matches `expected.json`, and writes a
  backup that iOS `MediaFixtureExportTests` and the Android backup tests read back.

### Sync

- Supabase sync (`contracts/fixtures/sync`) is ported in Phase 3 behind the merge-case fixtures.
- Flutter uses the same tables and tombstones as the native apps, so a Flutter device can sync with a native one
  during rollout.

## 4. Player: media_kit

- `media_kit` + `media_kit_video` + `media_kit_libs_video` (libmpv on iOS and Android).
  - One engine on both platforms, close to iOS's `MPVEngine`.
  - It plays HLS, MP4, MKV/WebM and ASS/SSA subtitles natively.
- **Headers:**
  - `Media(url, httpHeaders: {...})` sets mpv's `http-header-fields`. The same values are applied as `user-agent`
    and `referrer` properties, because some CDNs check those and not the raw header (iOS `MPVEngine.swift:255-263`
    does this).
  - The headers are normalised like Android's `StreamHttp.build()`: Referer, Origin derived from Referer, User-Agent
    and Cookie.
  - Rule: never a bare `NativePlayer` open without the headers; one `StreamOpener` builds every `Media`.
- **Streams that need the source's own HTTP client:**
  - Some Aniyomi sources need cookies, signed key requests or Cloudflare clearance. For those, a localhost proxy in
    the Kotlin plugin forwards every m3u8, segment and key request through the extension's OkHttp client.
  - Zangetsu does this (`AniyomiVideoProxy` + `HlsRewriter`). We write our own; the idea is not copyrighted.
  - On iOS the same proxy runs in Swift on `URLSession`.
- **What the native apps have that media_kit lacks, and the plan for each:**

  | Gap | Plan |
  | --- | --- |
  | Picture in Picture and AirPlay on iOS | Fall back to AVPlayer through `video_player` for HLS/MP4 when the user starts PiP or AirPlay. The native app's "Automatic" mode already switches engines, and the `Player` interface keeps both behind one API. |
  | ExoPlayer decoder quirks on weak Android TV boxes | `hwdec=mediacodec-copy`, then `mediacodec`. ExoPlayer (`video_player`) stays as the fallback engine, picked per device and remembered. |
  | Background audio and lock-screen controls | `audio_service`. |

- **Subtitles:** external subtitles (OpenSubtitles, Stremio) are added through mpv `sub-add`. The style settings map
  to mpv `sub-*` options.
- **Spike (Phase 1):** play `contracts/fixtures/hls` streams and one live HLS stream that needs a Referer and a
  custom User-Agent, on an Android phone, an Android TV emulator and an iPhone. A stream that returns 403 without the
  headers proves they are sent.

## 5. Extensions: Mihon/Aniyomi via Kotlin on Android, Zero JVM on iOS

Today there are three hosts with the same shape:
- Yorin Server.
- The iOS on-device runtime (`docs/ios-on-device-extensions.md`), which exposes
  `call(method, json) -> json` with the methods `repo`, `install`, `sources`, `popular`, `latest`, `search`,
  `filters`, `details`, `chapters`, `pages`, `image` and `preferences`.
- Android's `mihon.data.extension.host` package (`ExtensionIndex`, `ExtensionSupport`, `FilterJson`, `RepoRedirects`,
  `AniyomiStremio`), with fixtures in `contracts/fixtures/extension-host`.

The Flutter app uses **that one JSON protocol** through a federated plugin, `packages/yorin_extensions`:

```dart
abstract interface class ExtensionHost {
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args);
  Stream<HostEvent> events(); // install progress, Cloudflare challenge needed, log lines
}
```

### Android (`yorin_extensions_android`, Kotlin)

- It loads extension APKs in ART the way Mihon does: `ExtensionLoader` logic and `DelegateLastClassLoaderCompat`.
  - Private extensions live in `filesDir/exts`, the same folder as today, so installed extensions survive the
    migration.
  - Before loading, it checks the lib version against `ExtensionSupport.SUPPORTED_LIB_VERSIONS` and makes the file
    read-only (Android 14 refuses writable dex files).
- It **reuses the Kotlin modules as they are**: `source-api`, `core`'s network (OkHttp + Cloudflare interceptor) and
  `mihon.data.extension.host`. We move them into a plain Gradle build at `apps/flutter/packages/yorin_extensions/android`
  as included builds, not copies, while the native app still exists.
- **Channel:**
  - The Flutter side uses one `MethodChannel` named `yorin/extensions` and passes JSON strings, which matches the iOS
    `call` signature exactly.
  - Page images take a second path, because 5 MB pages through a codec are slow. `image` returns a
    `content://` / file path in the plugin's cache, or the plugin serves bytes from a localhost endpoint that the
    image widget loads with headers.
  - Pigeon can come later if the JSON stops being enough.
- **Cloudflare and WebView login:**
  - The plugin opens a native `WebViewActivity` on the extension's `OkHttpClient` cookie jar.
  - Cookies are mirrored to Dart's cookie jar so `media_kit` requests carry them.
- **Aniyomi:** the same plugin, through the `AniyomiExtensionLoader` logic. `getVideoList` results become `Stream`
  JSON with headers, and the player uses those as section 4 describes.

### iOS (`yorin_extensions_ios`, Swift)

- It wraps the existing `LocalExtensions` runtime: Zero JVM + jlink'd class library + Android shim, as a signed
  20 MB download, with dex2jar on install. The same `call(method, json)` goes through a `FlutterMethodChannel`.
- It moves from MangaKit `SourceRuntime/LocalExtensions/` into the plugin as a Swift package dependency, not a copy.
- OkHttp's last hop to `URLSession` and the cookie sharing stay as they are.
- It is a beta in Yorin Dev today. The Flutter app keeps the same gate: it is offered when the support check
  passes, and otherwise Browse shows the JS sources only.
- App Store and sideload builds both get the gate. A downloaded interpreter is a review risk on the App Store, and
  today's iOS distribution is the sideloaded IPA (section 9).

### JS sources (both platforms)

- The `shiori-extensions` manga and media sources, the media prelude and `__mediaHost` run in QuickJS (`flutter_js`)
  with the host API from `docs/media-runtime.md`: one context per source and the same network guard.
- **Aidoku WASM sources:**
  - iOS runs them today in `AixRuntime` (WasmKit).
  - In Flutter, the iOS side keeps them in Swift behind the same plugin pattern (`yorin_aix`). Android gets them
    only if a Dart WASM runtime proves good enough. That is a Phase 3 decision.

### The spike (Phase 1)

On an Android device, install one Mihon extension APK from a repo, call `popular`, then `details`, `chapters` and
`pages`, and show a page image in Flutter. Done means: a real source's first page appears in the reader, and the
`extension-host` fixtures pass through the plugin's JSON layer.

## 6. TV

- **Android TV:** the same APK, as today.
  - The manifest marks leanback and touchscreen as optional and adds the `LEANBACK_LAUNCHER` category and banner.
  - When `isTelevision` is true (UI mode `TELEVISION` or the `android.software.leanback` feature), the shell switches
    from the tab bar to a **side rail**, with the sections of today's `TvSection`.
  - Shared widgets get TV variants: `TvFocusable` (scale and border on focus), D-pad row and grid traversal
    (`FocusTraversalGroup` + `DirectionalFocusIntent`), a back-press guard, and posters at 10-foot sizes from
    `TVTheme.swift` (safe area 80×60, 8-pt spacing unit).
  - The player gets D-pad seek and a TV control overlay.
  - The reader on TV is secondary, but it works with the D-pad.
  - Blur is turned off on devices with under 2 GB RAM (an idea from Zangetsu).
- **Apple TV:** it stays native SwiftUI (`YorinTV`).
  - Flutter has no supported tvOS embedder; the community forks lag releases.
  - Its data model is the same `tachiyomi.sqlite` and sync contract, so it keeps working against Flutter phones.
  - This should be looked at again once Flutter supports tvOS officially.
- **Pairing:** QR sign-in (`yorin://login?code=`) and "Receive from iPhone" over the LAN keep their protocols. The
  Flutter app implements the sender side.

## 7. Friends / plain split, and the contracts

- **Build flag:** `--dart-define=YORIN_SOCIAL=true|false` plus two flavors.
  - Android flavors `plain` (`app.yorin`) and `friends` (`app.yorin.friends`). The `nightly` flavor is `app.yorin.nightly`.
  - iOS schemes `Yorin` (`app.yorin.ios`) and `YorinFriends` (`app.yorin.ios.friends`). `nightly` is
    `app.yorin.ios.nightly`.
- **Keeping social code out of plain builds:**
  - Social code lives only in `lib/social/` and is reached through an abstract `SocialFeatures` provider, the same
    seam as iOS `SocialFeatures.swift`.
  - `main_friends.dart` overrides the provider with `FriendsSocialFeatures`. `main.dart` (plain) never imports
    `lib/social/`.
  - Dart only tree-shakes what is not reachable. A separate **entry point** is therefore stronger than `if (const
    bool)`, so we use both.
- **Leak guard:** `apps/flutter/tool/leak_guard.sh` checks the plain build's `libapp.so` / `App.framework`, the
  assets and the plist/manifest. It looks for the same markers as `apps/ios/scripts/leak-guard.sh`: the League host
  and tables, the social type names, the Friends plist keys and the Cards pack. CI runs it on the plain APK and IPA.
  YOR-6 extends to Flutter.
- **Supabase:**
  - Accounts and sync use the `yorin` project through `supabase_flutter`, with the redirect `yorin://auth-callback`.
  - The Friends League uses its own project, configured only in the Friends flavor (`--dart-define-from-file`, never
    committed).
- **Contracts:**
  - `test/contracts/` runs every fixture family that the native apps run: backup, sync merge cases,
    `logic-cases.json`, anime-match, anime-detect, hls, subtitles, stremio, extension-host, and so on.
  - YOR-5 gains Flutter as a fourth platform that must pass.
  - During rollout, a Flutter-written backup must read on native iOS, native Android and desktop.
- **Parity:** `docs/PARITY.md` gets a Flutter column in Phase 2. When the Flutter app becomes the released app,
  the iOS and Android columns are both filled from it.

## 8. Migration to the frozen app IDs

The Flutter app **is** the next version of the existing apps:
- Same applicationIds and bundle IDs.
- Same Android signing key (config `shiori`).
- Same URL schemes, tracker OAuth hosts and release asset names (`Yorin*.apk`, `Yorin*.ipa`).

Installed apps update in place (YOR-7); nobody reinstalls.

| Item | Android | iOS |
| --- | --- | --- |
| App id | `applicationId` `app.yorin` / `.friends` / `.nightly`. The Kotlin `namespace` may change (it is not the id). Today's `.foss`/`.debug`/`.benchmark` suffixes are kept for those build types. | `PRODUCT_BUNDLE_IDENTIFIER` as in `apps/ios/project.yml`. The `NSUserActivityTypes` `app.yorin.reader.manga`/`.chapter` stay. |
| Signing | Same keystore through `keystore.properties`, never read by agents. | Same team, automatic signing. |
| `versionCode` / build number | Continues above the last native build, never lower. | Continues above the last native build. |
| URL schemes | `yorin` (`yorinnightly`), `tachiyomi://add-repo`, `mihon://extension-store`, the `mihon://<tracker>-auth` hosts, `app.mihon://comick-auth`. | `yorin` / `yorin-nightly`, queried `sidestore`, `altstore`. |
| Database | One-time importer: `tachiyomi.db` + `media.db` + `novel.db` + `account.db` (Mihon schema) → `tachiyomi.sqlite` (canonical). The old files are not deleted. | Opens `Application Support/tachiyomi.sqlite` in place. |
| Settings | Read old prefs once into the Flutter store. | Read `UserDefaults` once, with the same mapping as `ShioriExtras.settings`. |
| Secrets | Account and Friends tokens move to `flutter_secure_storage`. | Same Keychain service names; nothing moves. |
| Extensions | `filesDir/exts/*.ext` reused in place. | `Application Support/Extensions` and the downloaded runtime reused. |
| Downloads | Mihon's download folder layout is kept; the Flutter downloader reads and writes it. | The iOS downloads folder layout is kept. |

**The importer:**
- It is tested in Dart against database files from the real native apps: demo data, built by the native apps' own
  tests and saved under `contracts/fixtures/migration/`.
- It runs inside a transaction into a new file, swaps the file in only after it succeeds, and keeps a backup first.
- One bad title, server or login does not stop the update: everything else comes across, and each thing that did not is
  saved by name (`MigrationIssue`, `lib/data/importer/migration_issue.dart`). The welcome page lists them, and
  Settings › **Finish the update** keeps them with a button for each fix until they are fixed or marked as done
  (boards: `docs/design/finish-the-update/`). On Android "Try again" merges only the named titles, read from the
  pre-Flutter copy; the rest of the library is not touched.
- A full disk rolls everything back, and the next start tries again.
- If the whole import fails, the app still opens. It offers "Restore from backup" with an automatic `.tachibk` that the last native
  version wrote.
- `apps/flutter/tool/update_test/android/run.py` installs the native app on an emulator, seeds it, installs the
  Flutter app over it and checks what came across (cases: update, killed, twice, downgrade).
  `apps/flutter/tool/update_test/ios/run.py` does the same on a simulator (update, killed, twice), PIN in the Keychain
  included.
- A release-gate step: the **last native release before the switch** writes an automatic backup on launch. Users
  therefore have a `.tachibk` even if the importer has a bug.

**The pre-switch backup** (branch `native/pre-switch-backup`, not merged until the maintainer picks the last native
release):

| | Android | iOS |
| --- | --- | --- |
| File | `filesDir/pre-switch-backup/yorin-pre-switch-<versionCode>.tachibk` (app-private, no permission needed) | `Documents/Backups/yorin-pre-switch-<CFBundleVersion>.tachibk` (next to the automatic backups, visible in Files) |
| Flutter path | `getApplicationSupportDirectory()/pre-switch-backup` (`AndroidImportPaths.preSwitchBackupDir`) | `getApplicationDocumentsDirectory()/Backups` (`PreSwitchBackup.iosDirectory`) |
| Writer | `PreSwitchBackupWorker` (one-time WorkManager job from `App.onCreate`, no notification) | `PreSwitchBackup.writeIfNeeded` (launch chores, `.background` task) |
| Content | `BackupCreator` with every option on, private settings included | `AppDatabase.writeBackup` with novels, every novel chapter and every episode |

- Written once per build, independent of the automatic-backup setting: skipped when this build's file exists.
- Written as `<name>.partial` and renamed when complete, so a file with the final name is whole. Older
  `yorin-pre-switch-*` files are removed after a new one is written; automatic-backup pruning never touches them.
- A failure is logged and tried again on the next launch; launch never waits for it.
- Flutter: `lib/data/importer/pre_switch_backup.dart` (`PreSwitchBackup.newestIn`, highest build wins). The Android
  importer's "Restore from backup" restores it first, then falls back to the newest `<storage_dir>/autobackup` file.
  The iOS settings importer's failure screen should use `PreSwitchBackup.iosDirectory` the same way.
- The file is a snapshot of the day the user first opened that build. Ship the last native release close to the
  switch, so the snapshot is recent.

**Other native stores** (each a `LegacyImportExtension` registered in `android_import_bootstrap.dart`, which also runs
them once for installs that updated before, `_catchUpSources` revision 3; whatever they cannot move is a `MigrationIssue`):

| Native Android | Flutter | Note |
| --- | --- | --- |
| `<external files>/covers/custom/<md5 of manga id>` | `custom_covers/<new manga id>.jpg` | found by hashing each old manga id; `legacy_file_stores.dart` |
| `files/novel-custom-font/font.<ext>` | `novel-reader-font.json` | family from the old reader settings |
| `files/nuvio-plugins/{state.json, scripts/}` | `Plugins/{plugins.json, scripts/}` | a script whose hash changed is not trusted: the plugin asks for an update |
| `files/anime-season-sources.json` | setting `anime.seasons.sourceMap` | hits only; misses last a day |
| `shared_prefs/stremio_import.xml` | `shared_preferences` `stremio_import_*` | e-mail and the last import's marks |
| `shared_prefs/active_downloads.xml` | named in the issue list | the Flutter chapter queue is in memory |
| `shared_prefs/tracking_queue.xml` | `readNativeTrackingQueue` (parser only) | sending it needs the retry queue of `flutter/gaps-settings` |
| `media-downloads/` + `exoplayer_internal.db` (Media3) | `MediaDownloads/<item>/` + `index.json` | background, one at a time, `legacy_media_downloads.dart` and `LegacyMediaDownloads.kt`; the old copy is deleted only after the new one is saved and whole; HLS is rewritten with `HlsDownloadPlan`; unfinished or unconvertible ones are named |
| `files/translated_subtitles/<sha>/` | `<video>.<language>.translated.<format>` beside a converted download | the rest is named |
| `files/novels/{books,covers}` | same folders | read in place |
| `friends_covers`, `novellist_ids`, update errors, `chapters_to_delete` | caches or already moved | see `legacy_small_stores.dart` |

iOS: `Application Support/TranslatedSubtitles` is copied beside the downloaded episodes (`ios_translated_subtitles.dart`);
every other folder the iPhone app writes is read in place or is a cache (`ShioriCards`, `Translation`,
`library-tracking-matches.json`, `novel-bookfiles` live in Caches).

## 9. Phases

| Phase | Scope | Exit check |
| --- | --- | --- |
| **0** | This doc. | The maintainer reviews it. |
| **1** | `apps/flutter` app shell (tabs, router, iOS-look theme from `design/tokens.dart`); one path: browse a JS source → details → paged reader; **spike A**: Mihon APK on Android through `yorin_extensions`; **spike B**: media_kit playing HLS with headers. | `flutter analyze` clean, unit tests green, debug APK builds and runs on the emulator; both spikes demonstrated or their blockers written down here. |
| **2** | UI boards on the canvas (YOR-15) for the Flutter look; DB migrator + repositories on the canonical schema; backup codec passing every backup fixture; Library, Recents, Browse, Search, Settings; the full manga reader (paged, webtoon, double page); downloads. | Fixture tests green; a native iOS `tachiyomi.sqlite` opens and shows the library; a backup round-trips through iOS, Android and desktop. |
| **3** | Media (Stremio, Aniyomi, CloudStream if the plugin host allows), player with PiP fallback, novels, trackers, sync, Friends flavor and leak guard, Android TV shell, the Android importer. | All `contracts/fixtures` families green; leak guard passes on plain; TV D-pad walkthrough. |
| **4** | Beta as **Nightly** ids (`app.yorin.nightly` / `app.yorin.ios.nightly`), in place over the native nightly (decided 2026-12-29; phones and tablets, TV stays native), then the switch release of `app.yorin` and `app.yorin.ios`. | Importer tested on real devices of the maintainer; nightly users report no data loss for two weeks. |
| **5** | Retire `apps/ios` (except tvOS) and `apps/android`; update `CLAUDE.md`, release workflows, `docs/RELEASING-*`. | The native folders are archived in history only. |

## 10. Ideas from Zangetsu (ideas only, GPL-3.0)

**Worth borrowing**
- A **source health store** (ok/slow/fail per source), used for search ranking and failover.
- Pinned sources.
- **Next-episode precache** and link warm-up.
- A localhost header proxy for header-gated HLS and for casting.
- **Reader prefetch that writes bytes to disk** and reads each page's size from the file header to reserve its
  slot, instead of `precacheImage`. That reserves page height without decoding and avoids memory churn.
- **Auto-webtoon** when the first page's aspect ratio is 2.5 or more.
- Pull past the end to open the next chapter.
- A colour-matched hero from the cover.
- Low-end detection for TV.
- Phone as the TV remote.

**Avoid**
- God files.
- Service-locator calls inside widgets.
- Hive 2 (unmaintained).
- Six overlapping source systems.
- Firebase analytics.
- Pinned forks of plugins.
- Vendored GPL CloudStream classes. If we host CloudStream plugins in the Android plugin, we write the shim
  ourselves from the API's documented shape, as `docs/CLOUDSTREAM_SKYSTREAM.md` describes.

## 11. Risks

| Risk | Likelihood / impact | Mitigation |
| --- | --- | --- |
| The Android importer loses or garbles data (two different schemas) | Medium / high | Fixture DBs, a transactional swap, keeping the old files, the automatic backup from the last native release, and the Nightly phase. |
| iOS look on Android feels foreign (back gesture, system fonts) | Medium / medium | Keep the platform back handling and predictive back; use the system font per platform (SF on iOS, Roboto/Outfit decided on the boards); `CupertinoPageRoute` transitions on iOS, the platform default on Android. |
| `media_kit` gaps: PiP/AirPlay on iOS, hardware decoding on cheap TV boxes | Medium / medium | Second engine through `video_player` (AVPlayer / ExoPlayer) behind the `Player` interface. |
| The Zero JVM runtime on iOS and App Store review (downloaded interpreter) | High for the App Store, low for the sideload IPA | Keep the gate. The App Store build ships JS sources only, as today. |
| Mihon Kotlin modules pulled into a Flutter Gradle build: AGP/Kotlin version clashes | Medium / medium | Pin AGP/Kotlin to Flutter's template. Composite build with only `source-api`, network and `extension.host`; no Compose and no `app` module. Spike A proves it. |
| Page images over the platform channel are slow | Medium / medium | File paths or a localhost endpoint, not bytes on the channel. |
| Parity drift while the native apps keep shipping | High / medium | YOR-14 stays; Flutter gets a PARITY column; native feature work slows during Phases 2–3 by the maintainer's choice. |
| QuickJS vs JavaScriptCore behaviour differences in sources | Medium / low | Run the `shiori-extensions` test suite against both; prelude polyfills. |
| App size (libmpv ~25 MB per ABI, Flutter engine ~8 MB) | High / low | Split APKs per ABI as today (`release-android-apks`); the universal APK stays an option. |
| Memory on the shared 16 GB Mac (Gradle + Xcode + Flutter) | Medium / low | All builds go through `yorin-build-slot`. Flutter Android builds use the android lane; iOS builds use the ios lane. |
| GPL contamination from studying Zangetsu | Low / high | Ideas only; nobody pastes code; reviews look for it. |

## 12. Open questions for the maintainer

1. Android font: Outfit (brand) everywhere, or SF on iOS / Roboto on Android with Outfit for headings?
2. `contracts/backup/backup.proto`: a new contracts folder (recommended) or a hand-written Dart codec only?
3. Native feature work during Phases 2–3: freeze it, or keep porting to three codebases?
4. App Store: does the Flutter iOS app go to the App Store (JS sources only) or stay sideload-first like today?
