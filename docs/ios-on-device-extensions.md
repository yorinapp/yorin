# Extensions on iPhone (beta)

Yorin on iPhone and iPad runs Mihon manga extensions (later Aniyomi and CloudStream) on the device itself, with
no server. It ships as a beta in Nightly first. The goal is the smallest, fastest version of the idea Nobuyomi
proved (an interpreter-only Java runtime inside an iOS app): Nobuyomi's IPA is 119 MB, with 101 MB of runtime
files, and ours should add a fraction of that. Owner decision, 2026-12-14: "make our own thing, as optimized as
possible for small sizes, run it as a beta".

## Behaviour

1. Off by default. Settings › Sources › **Run extensions on this iPhone (beta)**. Turning it on downloads the
   extension runtime once (target ≤ 30 MB), shows its size first, and can be removed again in the same place.
2. With it on, a Mihon repository link (`index.min.json`, `index.json`, `index.pb`) added in Browse or Settings ›
   Sources lists its extensions, as it does on Android today; without it, iPhone keeps today's message (use a
   server). The app ships **no repositories or extensions**; people add their own.
3. Installing checks the APK's signature (v1–v3) against the repository's published key; a repository without
   one asks the person once and remembers the signer. Then the APK is converted once (dex2jar) and cached.
4. Before installing, the converted code is checked against what the runtime provides. An extension that uses
   something missing is marked "Not supported on iPhone yet" instead of failing later.
5. Installed extensions are ordinary sources in Browse, Search, title pages and the reader, through
   `InstalledSource`, exactly like Suwayomi sources. Library, history, tracking and backup need no new code.
6. The runtime starts on first use, not at launch. If it fails to start, the sources show a paused state with
   the reason; the library is kept.
7. With a Yorin Server connected, people can choose per repository where it runs; the default is on the device.

## Size and speed (the point of this version)

| Part | Nobuyomi | Ours |
| --- | --- | --- |
| Native JVM in the IPA | in a 65 MB binary (with mpv) | OpenJDK mobile port, Zero interpreter, minimal features (no JVMTI, JFR, management, CDS, JVMCI), Serial GC, `-Os`, dead-stripped: target ≤ 12 MB |
| Java class library | 23 MB, bundled | jlink: `java.base`, `java.logging`, `jdk.unsupported`, `jdk.charsets`, `jdk.localedata` with `--include-locales` for the app's languages, `--compress=zip-9 --strip-debug`; **downloaded**, not bundled |
| Android stand-ins | full `android.jar` 20 MB + AndroidCompat 17 MB | one small shim jar with only what extension-lib 1.3–1.6 extensions use (Uri, Base64, SharedPreferences, androidx.preference, WebView, Log, Html, …), shrunk with R8; downloaded |
| icu4j, Rhino, JNA, logback, koin, kotlin-reflect | 26 MB | dropped: JavaScriptCore for JS (already in `JavaScriptEvaluator`), plain `java.text` |
| Networking | OkHttp's own TLS in Java | OkHttp's last hop goes through JNI to the app's `HTTPClient` (URLSession): no TLS or crypto in the interpreter, and cookies, the Cloudflare `ChallengeSolver`, `NetworkGuard` and DNS settings are shared with the rest of Yorin |

Targets: IPA grows ≤ 15 MB; one download ≤ 30 MB; runtime memory ≤ 200 MB (`-Xmx` 160 MB); cold start ≤ 2 s on
an iPhone 13; a listing call ≤ 2× the same extension on a mid-range Android. The download is a release asset,
verified against an Ed25519 key built into the app before anything in it is loaded.

## Layout

Approved by the owner on 2026-12-14: the "Proposed: Extensions on iPhone (beta)" boards on the Yorin UI canvas
(iPhone & iPad page), copied to `docs/design/ios-on-device-extensions/`: `ios-ExtOff`, `ios-ExtDownloading`,
`ios-ExtOn`, `ios-ExtFailed`, `ios-ExtRepo`, `ios-ExtPaused`. The switch lives in Settings › Sources › Manga;
unsupported extensions stay visible with a badge; light-theme accent text must pass 4.5:1 (the boards use `#9C4E08`; the older boards' `#B25A0A` was a canvas colour, not an app token).
Browse, Search and title pages reuse the existing screens.

Decision (maintainer, 2026-12-15): repositories are added like any other. The switch ("Run extensions on this
iPhone") is the only control this feature adds; the separate "Add a Mihon or Aniyomi repository" input and its own
list are gone.
- Adding goes through the Sources page "+", Add, paste a link (`SourcesAddSheet`). With the switch off, a Mihon or
  Aniyomi link says the switch is needed and offers a button to turn it on, then reads the link.
- A Mihon repository appears under Manga's Extension repositories, beside the JS repositories; an Aniyomi repository
  under Anime's. Its page (`LocalRepositoryPage`) lists the extensions of that tab with Install, Update and the "Not
  supported on iPhone yet" badge, styled like `RepositoryPage`.
- Installed Mihon sources join Manga sources (`AppModel.sources`), and their covers and pages are fetched by the host
  with the extension's own headers and interceptors. Aniyomi extensions still reach the Anime tab as Stremio add-ons
  (`LocalAniyomiBridge`) until they become native media sources.
- Repositories run through a connected Yorin server join the same lists with a "Yorin server" badge (to do).

## Logic

- One Kotlin **extension host**, shared with Yorin Server (`docs/yorin-server.md`): repository index, signer
  check, dex2jar, class loading, and one call `call(method, json) -> json` (`repo`, `install`, `sources`,
  `popular`, `latest`, `search`, `filters`, `details`, `chapters`, `pages`, `image`, `preferences`, …).
- Pure rules with fixtures in `contracts/fixtures/extension-host/`: repository index parsing (all three formats),
  source ids (the same as Mihon's, so backups match Android), filter JSON, and the support check. The test
  extension is our own example extension built in the repo against a local test page, never a real one.
  Files: `repo-index.json`, `source-ids.json`, `filters.json`, `support-check.json` (README there); Android is the
  reference (`mihon.data.extension.host`, `ExtensionHostFixturesTest` in `apps/android/data`).
- Swift side in MangaKit `SourceRuntime/LocalExtensions/`: the JNI bridge, `LocalExtensionSource:
  InstalledSource`, and the runtime manager (download, verify, start).

## Data, backup, sync

Installed extensions, converted jars and preferences live in Application Support, not in the database. Sources
use Mihon's source ids, so a `.tachibk` from Android restores library entries that point to them. Whether iOS restores the
Mihon repository list (field 106) is checked in step 2. No new backup fields; no sync change.

## Parity

Android runs these extensions natively already; desktop gets the same host through Yorin Server. The
`docs/PARITY.md` row "Mihon extensions" moves iOS from "via server" to "beta, on device"; `features.ts` likewise.

## Plan

1. **Spike, 1 week (main session + `yorin:ios-dev`):** build the minimal Zero JVM for iOS device and Simulator
   from OpenJDK's mobile port; boot it in a test app; run the example extension's `popular` through the URLSession
   hop. Measure IPA growth, download size, cold start, memory, call time. Stop here if the targets are far off.
2. Host (Kotlin, shared with the server) and its fixtures: `yorin:contracts-keeper` (opus), then the host.
3. iOS bridge, runtime download and `LocalExtensionSource`: `yorin:ios-dev`; boards approved first.
   Status (2026-12-15, branch `ios/native-extensions`): runs in Yorin Dev with the runtime bundled
   (`tools/ios-runtime/dev-build-settings.sh`, ~19.5 MB more in the IPA); Settings › Sources › Manga › On this
   iPhone, the repository page and a Measure row. Simulator: cold start 0.9 s, install 0.6 s, first popular 0.27 s,
   memory 60 → 104 MB. Since then: the signed download (20 MB zip, Ed25519 manifest, progress, cancel and retry;
   `tools/ios-runtime/package.sh`), source settings through the host's `preferences`, and the Browse paused banner
   (ios-ExtPaused). Left: linking the VM into the plain and Nightly builds (their CI needs the static libraries), a
   release signing key and hosting for runtime.json, Mihon's `index.pb` repositories (host branch `host/index-v2`).
4. Beta in Nightly, manga only; collect which extensions fail and add what they need to the shim.
5. Later: Aniyomi anime extensions, then CloudStream through the same host.

## Out of scope

The App Store (it forbids running downloaded code; Yorin iOS is sideloaded). Bundled repositories. JIT.

## Open questions

1. Name in Settings: "Run extensions on this iPhone (beta)". Recommendation: keep it.
2. Ship the runtime as a separate download (recommended) or bundle it for a simpler first beta (+~30 MB IPA).

## Sources

- Nobuyomi (MPL-2.0): docs/ARCHITECTURE.md and ExtensionHost/README.md; IPA v0.7.3 measured 2026-12-14.
- OpenJDK mobile port (GPLv2 with Classpath Exception); Nobuyomi's build recipe has no licence and is not reused.
- Suwayomi AndroidCompat (MPL-2.0); dex2jar (Apache-2.0).
