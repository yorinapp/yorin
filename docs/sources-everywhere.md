# Every source format, in every app

Yorin aims to run every extension and source format listed on wotaku.wiki/ext/, in the native iPhone/iPad and
Android apps and in the new app (`apps/flutter`), at the same time. That page becomes the one place we point users
to for sources (owner, 2026-12-29). Repos stay the user's choice: no real repos, plugins or sites in code, tests or
notes, only example sources.

## Behaviour

1. **One Add flow for every format.**
   - A pasted link or deep link is detected and shows its format, "Works on this device", and the source list.
     This goes through the existing "Search, or paste any link" field and Add sheet (`docs/sources-page.md`).
   - Deep links: `tachiyomi://`/`mihon://`, `aniyomi://`, `cloudstreamrepo://`, `lnreader://`, `aidoku://`,
     `paperback://`, `mana://`, `suwatte://`, `hayase://`, `shosetsu://`.
     The iOS/Android URL-scheme lists get these schemes; frozen schemes are unchanged.
2. **Sources show up where they belong.**
   - Manga formats go to Manga, novel formats to Novels.
   - Anime and video go to Anime or Movies & TV, by the type the format reports.
   - Torrent providers (Hayase) feed the torrent engine as stream offers.
3. **Same health, same settings.**
   - Every format reports into source health.
   - A format's settings form (Paperback, Mana, Suwatte, Seanime `userConfig`) is drawn with our settings rows.
   - A format's WebView step (Cloudflare, Paperback `executeInWebView`, Seanime ChromeDP) uses the existing
     hidden WebView.
4. **What cannot run says so in words** ("Needs a music player, not in Yorin yet"). Nothing silently disappears.

## Engines: build each once, use it everywhere

The formats fall into three engines Yorin already has. Each new format is a **shim** on one of them. The shim is
written once and loaded by every app, so iOS, Android, the new app and desktop stay identical.

| Engine | Already runs | New formats (shim) |
| --- | --- | --- |
| **JVM host** (Android DexClassLoader; the iOS embedded JVM) | Mihon, Aniyomi, CloudStream | Tsundoku (novel text pages on the Mihon loader), Kotatsu (a `MangaLoaderContext` for user-added parser JARs), Shosetsu (luaj on the JVM with our OkHttp/Jsoup), IReader (APK/JAR, with Ktor and Ksoup on the host) |
| **JS host** (JavaScriptCore/QuickJS with fetch, HTML parser, store) | Yorin JS sources, LNReader, Stremio, Nuvio | Sora, Hayase (torrent, subtitle and web-seed sources), Paperback 0.9 (0.8 through its compat layer), Mana, Seanime providers (manga, online stream, anime torrent), Suwatte runners, IReader JS bundles |
| **WASM host** | Aidoku (iOS, desktop) | Aidoku on Android, both apps |

- **JS shims** are plain JS preludes in `contracts/source-shims/<format>/`, the same file on every platform, like the
  mediaApi prelude.
- **JVM shims** are one small Kotlin library built to a dex/jar and shipped with the extension runtime, so Android
  and the iOS JVM load the same bytes.
- **Licences:** Kotatsu, Shosetsu and Seanime are GPL-3.0, and Echo has its own copyleft licence. Their code is
  never copied or bundled. Shims are written fresh against the published interfaces and types (MIT/ISC for
  Paperback, Mana, Suwatte), and user-added plugins are downloaded at run time only.

## Status today

| Format | iPhone/iPad | Android | Desktop | New app |
| --- | --- | --- | --- | --- |
| Mihon manga | Works | Works | Works (Yorin server) | Android works; iOS runtime to wire |
| Aniyomi anime | Works | Works | Works (Yorin server) | Android works; iOS to wire |
| CloudStream | Works | Works | Works (Yorin server) | Android works; iOS to check |
| Stremio, Nuvio | Works | Works | Works | Works |
| LNReader | Works | Works (`lnreader://` link added 2026-12-29) | Works | Works |
| Aidoku | Works | Works | Works | Works |
| OPDS, Jellyfin, Suwayomi, Komga, local | Works | Works | Works | Works |
| Sora, Hayase (torrent, subtitle, web-seed; Usenet refused) | Works (2026-12-29) | Works (2026-12-29) | Works (2026-12-29) | Works on iOS and Android (2026-12-29): shims in the media runtime; Hayase torrent offers join the stream lists |
| Tsundoku | Works (2026-12-29): the host's `novel` sources are Novels sources (`NovelPlugin(hosted:)`, `pageText`) | Works (2026-12-29) | Missing: same host | Android: the Kotlin host files `isNovelSource` sources under Novels (`novel` flag, `pageText`); `MihonNovelPlugin` lists them in Novels (browse, search, chapters, reader). iOS: with the JVM host |
| Paperback 0.9 and 0.8, Mana, Seanime (manga, online stream, anime torrent), Suwatte, IReader JS | Works (2026-12-29) | Works (2026-12-29) | Works (2026-12-29) | Works on iOS and Android (2026-12-29): JS shims in the manga, media and novel runtimes |
| Kotatsu parser files, Shosetsu, IReader APK/JAR | Works (2026-12-29, through the embedded JVM or a connected Yorin server) | Works (2026-12-29, see step 4 below) | Missing | Android: through `:source-hosts` in the `yorin_extensions` plugin (`hosted.*` calls; Kotatsu in Manga, Shosetsu and IReader in Novels). iOS: the `hosted.*` calls through `LocalExtensionJVM` or a server's `mihon/call`; Kotatsu in Manga, Shosetsu, IReader and Tsundoku in Novels (`NovelPlugin(hosted:)`) |
| Echo (music) | Out of scope until Yorin has a music player | | | |

## Plan

Each step lands on native iOS, native Android and the new app in parallel (owner: all three until the switch).
Desktop follows from the same shims (YOR-14). Every format gets a fixture folder `contracts/fixtures/sources/<format>/`:
an example source written by us plus the expected results, and every app must pass it (YOR-5).

1. **Close the gaps in formats we have** (S): Aidoku on native Android (LNReader and OPDS were already there: only the `lnreader://` link was missing); Mihon, Aniyomi and
   CloudStream on the new app's iOS side; Aidoku on the new app's Android side.
   **Aidoku on Android (2026-12-29): the desktop's Rust crate through JNI.** `apps/android/aidoku-core` is a JNI
   library (`libyorin_aidoku_jni.so`) on `apps/desktop/crates/yorin-aidoku` (wasmi, the same imports, packages, filters
   and settings as iOS and desktop), built like `torrent-core` for arm64-v8a and armeabi-v7a. Chicory (a JVM
   interpreter) and wasm3 were passed over: they would be a second host to keep identical to the Rust one, and the
   Flutter app's Android side can load this same library later. The network, the settings store and the log stay in
   Kotlin (`AidokuHost`): a source's requests go through the app's OkHttp client, so cookies, Cloudflare and the user
   agent behave as for every other source. The shared fixture is `contracts/fixtures/sources/aidoku/` (example
   package and expected results); novels (Aidoku text pages) are left out on every app for now.
2. **Cheap shims** (S): Tsundoku (JVM) and Sora and Hayase torrent sources (JS).
   **Done on native iOS and desktop (2026-12-29):** both JS shims are bundled byte for byte (`shims.sha256` checked before
   loading), run in the existing media JS contexts (JavaScriptCore, QuickJS) and pass `sora/cases.json` and
   `hayase/cases.json` (iOS `SourceShimFixtureTests`, desktop `crates/yorin-media-src/tests/shims.rs`) and `format-links.json`
   (`SourceFormats.detectFormat`, `formats.ts`). A Sora module installs as a media source (id from the module JSON
   address, unverified); Hayase manifests install per extension, their torrents join the anime streams (iOS
   `hayaseStreams`, desktop lookup lane) and subtitle sources add tracks (iOS). Tsundoku is blocked outside this repo: the
   shared Kotlin extension host must report `"novel": true` and answer `pageText`; iOS already reads the flag and keeps
   novel sources out of the manga list.
3. **JS formats** (M): Paperback 0.9 (+0.8), Mana, Seanime providers, IReader JS. Shared: the settings-form mapper
   and the WebView step. Suwatte runners moved up from step 5 because their shim came with the same fixtures.
   **Done on native iOS and desktop (2026-12-29):** the shims of `contracts/source-shims` (pinned by `shims.sha256`) run in
   the existing contexts: Paperback, Mana, Suwatte and Seanime manga providers as manga JS sources (a source is stored as
   one script that holds its repository entry and code; the shim is never stored), Seanime online-stream providers as media
   sources, Seanime anime torrent providers beside Hayase's, IReader JS sources as novel plugins (`ireader.<id>`).
   Host pieces: `__host.webview` with an `html` field (iOS `WKWebView`, desktop a hidden Tauri window that answers
   through `document.title`), md5, timers (`setTimer`), and the keychain for the shims' secure keys (`shim.pbsecure.*`,
   `shim.pb8secure.*`, `shim.manasecure.*`, `shim.sttsecure.*`). Fixtures: iOS `ShimFixtureTests`,
   `SeanimeShimFixtureTests`, `IReaderShimTests`; desktop `crates/yorin-js/tests/shims.rs`,
   `crates/yorin-novel/tests/ireader.rs` and the Seanime media cases. Settings forms show in the existing source settings
   sheet (unsupported rows greyed). Cloudflare: iOS turns a shim's Cloudflare error into the existing Open in WebView step
   and gives the cookies back through `saveCloudflareCookies`; desktop uses the existing challenge window, whose cookies
   the shared jar already sends. Not run, said in words: Paperback HTML and file chapters, OAuth and web-view form rows,
   Mana bridge Decrypt and DeriveKey, trackers, Seanime plugins and Go payloads (TypeScript payloads run through the bundled `ts-strip.js`), IReader APK and JAR (step 4).
   Shim repositories are listed and managed like the others (iOS Sources page, desktop Sources list): added, refreshed with the normal pass, removed (optionally with their sources), restored from backups (kinds `paperback`, `mana`, `suwatte`, `seanime`), and an installed source with a newer version in its repository shows Update and updates in place, keeping its settings and Keychain values. Seanime streams and torrent providers update by adding their manifest again.
   The IReader bridge calls stay `confirm` until checked against a real bundle on the maintainer's machine.
   **Native Android (2026-12-29):** all five shims and `common/` are bundled in `assets/media/` and pin-checked
   (`MediaShims.PINS`). The manga formats run in the JS manga context (`JsExtensionRuntime.loadShim`: the novel runtime's
   `prelude.js` and `vendor.js`, `shim-base`, `manga-base`, the shim, then `<loader>.load`), so an installed Paperback,
   Mana, Suwatte or Seanime manga source is an ordinary JS extension (`pkg` = `<format>.<repo hash>.<id>`). The host
   added `__host.setTimer`/`clearTimer`, `__host.webview` with `html` (the app's WebView and its cookies) and the
   Keystore-encrypted prefixes `shim.pbsecure.`, `shim.pb8secure.`, `shim.manasecure.`, `shim.sttsecure.`
   (`ShimSecureStore`); `md5` already existed. Settings forms are rows on `ShimSourceScreen` (Manage Sources), with a
   Cloudflare row that opens the WebView and hands the cookies back. Seanime streams are media sources
   (`MediaSourceManager.installSeanime`), its torrent providers are Hayase-shaped (`HayaseSourceManager`
   `installSeanimeTorrent`, `__seanimeRuntime`) and join the torrent lanes; IReader JS sources load through
   `NovelSourceManager.installIReader` into the novel runtime. Repos are kept (`JsExtensionManager.shimRepositories`)
   and travel in backups as `mangaRepos` kinds `paperback`, `mana`, `suwatte`, `seanime`, `ireader`
   (docs/media-backup-format.md, "ShioriExtras": IReader is one kind for JS and APK/JAR entries; apps keep the kinds
   they can't run and write them back; older backups with shim repos in field 4 or IReader indexes in field 6 still
   restore, `contracts/fixtures/backup/repo_layout_cases.json`). Every fixture of
   `contracts/fixtures/sources/{paperback,mana,suwatte,seanime,ireader}` runs in Android unit tests.
   **Step 3 in the new app (2026-12-29):** all of them run on iOS and Android. The manga formats install as JS manga
   extensions (`shim.<format>.<id>`, `JsExtensionManager.installShim`) whose script is composed from the novel runtime's
   `prelude.js` and `vendor.js`, the shared bases and the shim inside a private global (`JsSandbox.inline`);
   `__host` gains timers, WebView runs (`html`, `pollScript`, visible Cloudflare step through the in-app browser) and
   secure state for the keychain prefixes. Seanime streaming and torrent providers load in the media runtime
   (`MediaJsContext.loadSeanime`); IReader JS sources are novel plugins (`IReaderEnvelope`). The Add sheet detects each
   format (`format-links.json`, Flutter rows `works`), repositories are saved and backed up with the media and novel
   repositories, and the settings forms show in the source settings screen. Fixtures: `test/sources/js/
   js_shim_fixtures_test.dart`, `test/sources/media/shim_step3_test.dart`.
4. **JVM formats** (M): Kotatsu parser JARs, Shosetsu Lua, IReader APK/JAR.
   **Native Android (2026-12-29):** `:source-hosts` is an app dependency; `mihon/feature/hosts` wires it.
   - *Kotatsu:* a `.jar` link in the Add sheet downloads the file into `files/kotatsu/` and loads it with a
     `DexClassLoader` (app as parent, so the parsers link against the host's API declaration; a parsers library
     inside the file never replaces it). Android runs only code with `classes.dex`: a plain-class JAR is refused in
     words ("add a JAR or APK that already has classes.dex inside, convert it with d8"). No on-device D8 (the r8
     library would add about 10 MB), and the bridge is not a separate dex: it is part of the app's own dex, handed
     the file's loader (`KotatsuBridgeFactory.create(..., classLoader)`). Parsers list as manga sources
     (`HostedCatalogueSource`); a `domain` setting per parser is in its source settings. The JS bridge
     (`evaluateJs`) is not wired yet, so parsers that need it fail in words.
   - *Shosetsu:* a repository store (`ShosetsuManager`): add by `index.json` or `shosetsu://` link, list, install
     (the script, the libraries it `require`s, `md5` checked when given), update, remove; sources are novel sources in
     Novels (`HostedNovelPlugin`, `HostedNovelSources` beside `NovelSourceManager`).
   - *IReader:* a repository store (`IReaderManager`, Mihon-style index with `jar` or `IReader:` names): the APK is
     kept in `files/ireader/<pkg>/` and loaded with a `DexClassLoader` (never installed into Android); sources are
     novel sources in Novels, with their own preference store.
   - All three: Add sheet detection (`SourceLinks.detectFormat`, `format-links.json` Android rows are `works`),
     Manage Sources rows and removal, backups of the repositories and parser addresses in `ShioriExtras.mangaRepos`
     (kinds `kotatsu`, `shosetsu`, `ireader`; an IReader index is one row, restored into both the shim list and the JVM
     list), unit tests running the fixtures through the wiring.

   **The new app's Android side (2026-12-29)** compiles `apps/android/source-hosts` into the `yorin_extensions` plugin
   (`syncMihonMain`) and wraps every hosted source as a Mihon source of the extension host, so Browse, Novels, Manage
   Sources and the readers need no new call sites: a Kotatsu parser is a `CatalogueSource` (`HostedCatalogue`), a Shosetsu
   or IReader source is a Tsundoku-shaped novel source (`isNovelSource`, `fetchPageText` = the chapter's HTML,
   `HostedNovelCatalogue`), read in Dart by the existing `MihonNovelPlugin`. They are extensions of the host with the
   package names `kotatsu:<file>`, `shosetsu:<id>` and the IReader APK's own package, and `uninstall` removes them. Files
   live read-only under `filesDir/yorin_sources`. New calls (`hosted.repo` `{format, url}`, `hosted.install` `{format, ...}`)
   are documented in `HostedSources.kt`; the Dart side is `lib/sources/hosted`. Kotatsu JARs need dex code (a dexed JAR or an
   APK) and are loaded by a child-first `DexClassLoader`; the bridge package is built with D8 into the plugin's assets
   (`kotatsuBridgeDex<Variant>`, `assets/yorin_sources/classes.dex`) and defined again on the file's loader. A JAR of plain
   Java classes is refused in words (no on-device conversion). IReader APKs load with a plain `DexClassLoader` under the
   app (`ireader.core.*`, Ktor and Ksoup come from it). Shosetsu and IReader repositories are kept in the synced setting
   `manga.hostedSources.repositories` (`<format>|<address>`; sync carries it, backups write its lines as `mangaRepos`
   kinds `shosetsu` and `ireader` like native Android, never as a setting); the Add sheet, repository
   pages, Manage Sources (as extensions of the host) and the install queue treat them like the other repositories.
   **Settings:** Kotatsu parsers get a screen (domain, user agent, show suspicious; `HostedSettingsStore`, through the
   host's `preferences` call and the shared rows). Shosetsu and IReader have none: `:source-hosts` reads no Shosetsu
   `settings` table or `setSettings`, no custom search filters (`hasSearch` and the query only), and declares no IReader
   preference screen (only `Dependencies.preferences`, a per-source store the source itself uses); the fixtures hold
   none either. Adding them needs the runners to read those tables first (a `:source-hosts` change).
   **iPhone: "Not supported on iPhone yet"**, said in the Add sheet. It needs the shared Kotlin host (outside this
   repository: the iOS embedded JVM, Yorin Server) to take `:source-hosts` as a jar, add `org.json` to its classpath and
   answer, in its `call(method, json)`, `hosted.repo` and `hosted.install` as `HostedSources` does, `sources` with the
   hosted sources listed like Tsundoku (`"novel": true` for Shosetsu and IReader) and the usual manga calls and
   `pageText` for them; for Kotatsu the JVM host loads the JAR with `KotatsuHost.loadJar` as is. Then the two
   `flutterIos` columns of `format-links.json` flip to `works`.
   **Shared Kotlin host (yorin-server branch `engine/novel-hosts`, 2026-12-29):** the server build has `source-hosts`
   as a module (the same code as `apps/android/source-hosts`) and `extension-host` answers `hosted.repo`,
   `hosted.install`, `hosted.notLoaded`, Tsundoku's `novel` flag and `pageText`, `cookies`, `userAgent`, and an `http`
   part in errors (status, key headers, a 2 KB snippet, `cloudflare`). Kotatsu files and IReader APKs with dex code are
   converted with dex2jar; plain JARs load as is. The same jar reaches native iOS and the new app's iOS side through
   the on-device runtime (`:server:iosClasspath`) and desktop through Yorin Server's `mihon/call`; users get it with
   the next server release and iPhone runtime package.
5. **Long tail** (M): Suwatte runners (dormant project; done early, see step 3).
6. **Echo:** needs a music mode (player, queue, albums). Separate feature, own plan and boards.

Agents per step: `yorin:contracts-keeper` writes the shim's fixture first, then `yorin:ios-dev`, `yorin:android-dev`,
`yorin:flutter-platform-dev`/`yorin:flutter-dev` and `yorin:desktop-dev` in parallel, then `yorin:verify`. Each format
is tested with real user-added sources locally before it ships, never committed.

## Layout

No new screens. Format names and "Works on this device" appear in the existing Add sheet and source rows (approved
boards `docs/design/sources/`). The settings-form mapper reuses settings rows. Any new UI (Echo, a format-specific
sheet) gets boards first (YOR-15).

## Decisions (owner, 2026-12-29)

Plan approved ("go lets make all this"), with the recommended answers:
1. Desktop gets every step at the same time as the phones (parity).
2. Hayase Usenet (NZB) sources are skipped; torrent, subtitle and web-seed sources are in.
3. Echo needs a music mode: a separate feature with its own plan and boards, after step 5.

Dashboard: https://claude.ai/artifact/21kNXTtQjvjxwiQjda9C69

## Sources

wotaku.wiki/ext/ (the format list); Paperback toolchain and `@paperback/types`; Sora docs; Seanime extension docs;
Hayase wiki; Suwatte Daisuke types; kotatsu-parsers and the Kototoro plugin guide; Tsundoku; IReader and
IReader-extensions; Shosetsu kotlin-lib and extensions; `@mana-app/types`; Echo common (research 2026-12-29).
