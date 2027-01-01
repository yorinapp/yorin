# Source shims

A shim maps a foreign source format onto an engine Yorin already has, so one file serves every app (plan:
`docs/sources-everywhere.md`, "Engines"). JS shims are plain JS loaded into the existing JS contexts; JVM shims
are one small Kotlin library loaded by the existing Mihon loader. The fixtures each shim must pass are in
`contracts/fixtures/sources/<format>/`; the link detection for every format is
`contracts/fixtures/sources/format-links.json`.

| Path | What |
| --- | --- |
| `sora/sora-shim.js` | Sora modules as mediaApi 1 media sources (anime, movies, shows) |
| `hayase/hayase-shim.js` | Hayase torrent, subtitle and web-seed extensions; manifest v1/v2 parsing; NZB refused in words |
| `common/shim-base.js` | shared helpers for every step-3 shim: small web polyfills (console, TextEncoder, btoa, URL), the settings-row model |
| `common/manga-base.js` | turns a shim adapter into a manga JS source (host API 2, `__extension.default`); timers, state, webview helpers |
| `paperback/paperback-shim.js` | Paperback 0.9 (`Application`) and 0.8 (`App`, DUI forms) sources as manga JS sources |
| `mana/mana-shim.js` | Mana content sources as manga JS sources (its HTTP bridge, stores, WebView page, search forms); Mana book sources (document chapters) as LNReader plugins in the novel runtime |
| `suwatte/suwatte-shim.js` | Suwatte runners (daisuke 3) as manga JS sources (`NetworkClient`, stores, directory filters) |
| `seanime/seanime-shim.js` | Seanime manga providers (manga JS source), online-streaming providers (media source) and anime torrent providers (Hayase-shaped runtime) |
| `seanime/ts-strip.js` | sucrase 3.35.1's TypeScript transform (MIT, licences in its header and `ts-strip-licenses.txt`), built by `seanime/ts-strip/build.mjs`; loaded only for Seanime TypeScript extensions |
| `ireader/ireader-shim.js` | IReader JS sources (`runtime.js` + `<source>.js`, `SourceBridge`) as LNReader plugins in the novel runtime |
| `shims.sha256` | the pins every app checks before it loads a shim (like `media-prelude.sha256`) |
| `test/run.mjs` | reference runner for every shim's fixtures (fake hosts, the real media prelude and novel runtime); `--only <format>`, `--print` |
| `test/format-links.mjs` | reference check of `format-links.json`, with the desktop `detectLink` as fallback |
| `apps/android/source-hosts` | the JVM shims of step 4 (Kotatsu, Shosetsu, IReader), see "The step 4 host library" |

Run both with Node 22+ (`.ts` imports need type stripping):
`node contracts/source-shims/test/run.mjs && node contracts/source-shims/test/format-links.mjs`.

## Licence rule

Shims are written fresh against the published interfaces and docs of each format (module fields, function names,
result types). No host code of another app is copied, ever, and in particular no GPL code (Kotatsu, Shosetsu,
Seanime; Echo's copyleft licence). Bundled third-party code is permissive only and keeps its notice next to it
(`seanime/ts-strip.js`: sucrase and lines-and-columns, both MIT). User-added extensions are downloaded at run time and never bundled or committed.
Fixtures use only example sources written by us, on `*.example.test` hosts, with mocked HTTP.

## JS shims: how they plug into the existing hosts

Every app already runs `media-prelude.js` (mediaApi 1; the same bytes in
`apps/ios/Packages/MangaKit/Sources/MediaRuntime/Resources/`, `apps/android/app/src/main/assets/media/`,
`apps/desktop/crates/yorin-media-src/src/`, `apps/flutter/lib/sources/media/resources/`) in one context per
source, with the native bridge `__mediaHost` (`http`, `setTimer`, `clearTimer`, `log`, `parseHtml`, `aes`), and talks to
the source only through `__mediaRuntime.describe()` and `__mediaRuntime.invoke(method, argsJSON, callback)`. The
shims reuse that context and that protocol; they never touch the native bridge directly.

Each app bundles the shim files next to its prelude, checks them against `shims.sha256` (a mismatch refuses to load,
like the prelude), and evaluates them in this order. Contexts, limits, the network guard, Cloudflare handling,
settings storage (`__settings[__SOURCE_ID]`) and source health are the existing ones.

### Sora (`sora/sora-shim.js`)

Load order in a fresh media context:
1. `media-prelude.js`
2. `globalThis.__SOURCE_ID = "<id>"; globalThis.__soraModule = <the module JSON text or object>;`
3. the module's script (from its `scriptUrl`), as is: it defines `searchResults`, `extractDetails`,
   `extractEpisodes`, `extractStreamUrl` as globals
4. `sora-shim.js`: replaces `fetch` with Sora's (resolves to a String that also has `text()`, `json()`, `status`),
   adds `fetchv2(url, headers, method, body, redirect)`, and sets `__mediaExtension`

From then on the source is an ordinary media source: `describe()` reports `info.shim = "sora"`, and `search`,
`getDetail`, `getEpisodes`, `getVideoSources` work through `invoke` exactly as for Yorin JS media sources. So the
apps need no new call sites: install, list, search, title page and player are the media-source ones.
- Normal mode (`asyncJS` false): the shim fetches `searchBaseUrl` (with `%s` = the encoded query), the title page and
  the episode page, and passes the HTML to the module's functions. Async mode (`asyncJS`): the functions get the
  query or the URL and fetch themselves. `streamAsyncJS`: only `extractStreamUrl` is async.
- `type` (anime, movies, shows, or a combination) picks Anime or Movies & TV; `language` "English (DUB)" gives `lang`
  `en` and kind `dub`. Results: a bare URL, `{stream, subtitles}`, or `{streams, subtitles}` with label/URL pairs or
  `{title, streamUrl, headers}` objects; subtitles as a URL, label/URL pairs or objects. The prelude then
  normalises containers and subtitle formats.
- Install from a module JSON: the Add sheet reads it (`format-links.json`, format `sora`), fetches `scriptUrl`, and
  stores both; the source id follows the media sources' id rule, keyed by the module JSON's address.

### Hayase (`hayase/hayase-shim.js`)

Load order in a fresh context: `media-prelude.js` (for `fetch`, timers, base64), `__SOURCE_ID`, then
`hayase-shim.js`. Then:
- `__hayaseShim.parseManifest(text, manifestUrl)` → `{manifestVersion, name, extensions: [...]}`: every entry with
  `kind` (`torrent`, `subtitle`, `webseed`, `nzb`, `unknown`), `supported`, `reason` in words, the `code`, `icon` and
  `update` addresses resolved, and `settings` rows (`text`, `bool`, `enum`) from its `options`. Version 2 is
  `{manifestVersion: 2, extensions}`; version 1 is a bare array.
- `__hayaseShim.load(entryJSON, codeText)`: the code is an ES module; the shim rewrites `import X from
  './abstract.js'`, `export default …` and `export { x as default }` and runs it with `new Function` (both QuickJS and
  JavaScriptCore allow it). Any other `import` is refused in words. NZB entries load nothing.
- `__hayaseRuntime.describe()` → `{shim, shimVersion, info, methods, settings}`;
  `__hayaseRuntime.invoke(method, argsJSON, callback)`, the same callback contract as `__mediaRuntime.invoke`:
  - `test` → `true`.
  - `single`, `batch`, `movie` with `[query]` → `{offers, skipped}`. The query the app sends:
    `{anilistId, anidbAid?, anidbEid?, titles, episode?, episodeCount?, resolution ("1080" or "1080p"), exclusions,
    type?}`; the shim adds `fetch` and the source's `settings`. When the app sends no `anidbAid` (or, with an
    `episode`, no `anidbEid`), the shim first reads `https://api.ani.zip/mappings?anilist_id=<anilistId>` through
    `fetch` (as Hayase does) and fills `anidbAid` from `mappings.anidb_id` and `anidbEid` from
    `episodes["<episode>"].anidbEid`; one lookup per AniList id per context, a failure is retried after five
    minutes and leaves the ids out. Ids the app sends are kept. Each offer is a TorrentRef plus facts:
    `{title, url (magnet), infoHash (lower-case hex; base32 converted), fileIdx: null, sources ("tracker:<url>"),
    webSeeds, torrentUrl, seeders, leechers, downloads, size (bytes), date (ISO), accuracy, batch, best, sourceId}`.
    Results without a hash are in `skipped` with the reason; duplicates by hash keep the first. Web-seed results
    without a hash are `{url, infoHash: null, direct: true, …}` offers that play over HTTP.
  - `subtitles` with `[query]` → `[{url, lang, label, format, default}]`, the prelude's subtitle-track shape.

Where it plugs in, per app: the anime player's source picker already asks Stremio add-ons and Nuvio for torrent
streams by title; each installed Hayase torrent source joins that list (the query from the title's AniList id, its
titles, the episode and the quality setting), and its offers go to the existing torrent engine (and to TorBox's
cached check) like a Stremio `infoHash` stream. Subtitle sources join the external subtitle list (like OpenSubtitles).
Hayase sources live under Anime › Sources, with their settings rows and source health.

## Step 3 and 5 shims: manga, Seanime and IReader

### Manga context (Paperback, Mana, Suwatte, Seanime manga providers)

These run in the manga JS source context every app already has (host API 2: `__host.http`, `webview`, `parseHtml`,
`prefGet`/`prefSet`, `md5`, `base64Encode`/`Decode`, `log`; `__extension.default.describe/invoke`). Load order in a
fresh context:
1. the novel runtime's `prelude.js` and `vendor.js` (`shared/novel-runtime/dist`): `vendor.js` gives `__vendor.cheerio`,
   which Paperback 0.8, Suwatte (`require("cheerio")`) and Seanime (`LoadDoc`) need (Paperback 0.9 and Mana
   bundles carry their own parser)
2. `common/shim-base.js`, then `common/manga-base.js`
3. the format shim, then `__<format>Shim.load(entryJSON, codeText)`:
   - Paperback: entry `{source (the versioning.json entry), builtWith, repoUrl}`, code `<repo>/<id>/index.js`
     (0.9: the IIFE `source`; 0.8: the UMD `Sources` bundle). `builtWith.types` below 0.9 picks the 0.8 API.
   - Mana: entry `{source (a sources.json entry), repoUrl}`, code `sources/<path>.mana`.
   - Suwatte: entry `{runner (a runners.json entry), listUrl}`, code `runners/<path>.stt`.
   - Seanime: entry `{manifest, manifestUrl, transpiled?}`, code the payload (or `payloadURI`'s text). When the
     manifest's `language` is `typescript`, the context also loads `seanime/ts-strip.js` (any time before `load`;
     only then, it is 187 KB) and the shim strips the types before it runs the payload; `transpiled: true` skips that.

From then on it is an ordinary manga JS source (`getPopularManga`, `getLatestUpdates`, `getSearchManga`,
`getFilterList`, `getMangaUpdate`, `getPageList`, `getImageRequest`). `describe()` adds `shim`, `shimVersion`,
`version`, `nsfw`, `settingsForm` and `cloudflare`. Four new `invoke` calls, used only when `describe()` says so:
- `getSettingsForm []` → `{sections: [{title, footer, rows}]}`. Rows: `select` (`value`, `options [{value, label}]`),
  `multiSelect` (`value` array, `minCount`, `maxCount`), `toggle`, `text` (`secret`, `placeholder`), `stepper` (`min`,
  `max`, `step`), `label`, and `unsupported` (shown greyed with "Not supported in Yorin yet"). Every row has `key`,
  `title`, `subtitle?`. Nested forms (Paperback navigation rows, DUI navigation buttons) are flattened into sections
  with keys `outer/inner`.
- `setSetting [key, value]` → the refreshed form (values change other rows); `label`/`unsupported` rows fail with
  "Not supported in Yorin yet".
- `getCloudflareRequest []` → `{url, headers}` or null: the page to open in the visible WebView when a call failed
  with a Cloudflare error (Paperback 0.9 `CloudflareError`, 0.8 `getCloudflareBypassRequestAsync`, Mana
  `cloudflareResolutionURL`, Suwatte `cloudflareResolutionURL` or a thrown `CloudflareError`: its URL, else the page
  that was asked for last). The host opens it with `__host.webview` semantics (`visible: true`), lets the user
  pass the check, then calls
- `saveCloudflareCookies [[{name, value, domain, path}]]` with the cookies the WebView ended with; the shim gives
  them to the source (Paperback 0.9 `saveCloudflareBypassCookies`) and the host also keeps them in its cookie jar for
  that source as today.

Source state lives in the host's preference store under `shim.<key>`, values stored as JSON text (so iOS's
String-only store keeps them). Keys that must go to the keychain instead (the host decides by prefix):
`shim.pbsecure.*` (Paperback 0.9 secure state), `shim.pb8secure.*` (0.8 keychain), `shim.manasecure.*`,
`shim.sttsecure.*`. Chapter `url`s are `<mangaId>\t<chapterId>`; a page with headers has `url` = `{"headers":{...}}`
and `getImageRequest` returns them.

What each host must provide, per format:
- **Paperback**: `responseType: "base64"` on every request (answers can be binary: 0.9 gets the real bytes as the
  `ArrayBuffer`, 0.8 `response.rawData` as a `Uint8Array` beside `data`, the text in the Content-Type's charset,
  UTF-8 by default; `App.createRawData`/`createByteArray` pass bytes through); `vendor.js` before the shim (0.8 sources get `cheerio`); `__host.webview` with an `html` field
  (load given HTML at `url`, for `executeInWebView`) and `pollScript`; `md5` (`crypto_md5Hash`); keychain for the
  secure prefixes. Not run: `html` and `file` chapters (said in words), OAuth/web-view form rows (unsupported rows).
- **Mana**: bundles that leave `moment` to the app get dayjs (`vendor.js`) as `moment`, with `moment.utc` (UTC
  parse, read and format, through a small UTC mode the shim adds to dayjs), `moment.unix`, `moment.isMoment`; optional `__host.setTimer(ms, fn)` / `__host.clearTimer(id)`; without them `setTimeout` under 1 s fires on
  the next turn and longer ones never fire. `__host.webview` (`WebViewPage`); keychain for `shim.manasecure.*`. Not
  run: bridge `Decrypt`/`DeriveKey`, raw-image pages, trackers (all said in words). Document chapters run in Novels
  (below, "Mana book sources"); in the manga context one says so in words.
- **Suwatte**: `vendor.js` (`require("cheerio")`; `he` is built in; anything else, such as lodash, fails in words);
  keychain for `shim.sttsecure.*`. Query parameters and form bodies are encoded as the app does (bracket arrays:
  `k%5B%5D=a&k%5B%5D=b`, objects `k%5Bsub%5D=v`); the globals `CloudflareError` and `NetworkError` exist for sources. Trackers are refused in words.
- **Seanime (every kind)**: the extension sees Seanime's runtime as its type definitions publish it: `fetch` answers
  a FetchResponse whose `text()` and `json()` are synchronous (awaiting them works too), with a plain `headers`
  object (lower-case names, plus `get`), `rawHeaders`, `cookies`, `contentType`; `LoadDoc(html)` → `$(selector)`
  with the DocSelection API on cheerio (`attr`, `attrs`, `children`, `closest`, `contents`, `contentsFiltered`,
  `data`, `each`, `end`, `eq`, `filter`, `find`, `first`, `has`, `hasClass`, `html` (null when empty), `is`, `last`,
  `length()`, `map` (a plain array), `next`/`nextAll`/`nextUntil`, `not`, `parent`/`parents`/`parentsUntil`,
  `prev`/`prevAll`/`prevUntil`, `siblings`, `text`; callbacks get selections; cheerio-style `$(el)`, `.get()` and
  numeric `length` keep working); `$habari.parse(name)`, a small release-name parser written for Yorin (group,
  title, season, part, episode and ranges, resolution, version, year, checksum, extension, common terms); `Doc`,
  `__isOffline__`. `userConfig` fields are settings rows (`text` → text, `switch` → bool, `select` → enum with its
  options); before the payload runs (and before a TypeScript payload is converted), every `{{name}}` that names a
  field is replaced with the stored value, else the field's default, as Seanime does (other `{{…}}` stay as they
  are). When a value changes, the provider is rebuilt from the original payload with the new value on its next
  call, so no reload is needed. Search and smart search always get a full `media` (`id`, `idMal`, `status`, `format`,
  `englishTitle`, `romajiTitle`, `episodeCount`, `absoluteSeasonOffset`, `synonyms`, `isAdult`, `startDate {year,
  month, day}`): unknown numbers are null, `format`/`status` "", `startDate` always an object. Streams build it from
  the query (or `options.media`, the third `search` argument, when a host knows the AniList entry: pass it whenever
  searching a source for a known title, as providers look titles up by `media.id`/`idMal`; every app does, for a typed
  search too, with the AniList entry the words name). A streaming provider's ids are its
  own keys, not paths: never open one as a page; torrents from
  the query and the ani.zip mapping when the shim read one.
- **Seanime manga providers**: `vendor.js` (`LoadDoc`); nothing else new. Search only: Popular and Latest say
  "search it instead".

### Seanime streaming and torrent providers (media context)

Load order in a fresh media context: `media-prelude.js`, `__SOURCE_ID`, the novel runtime's `vendor.js` (for
`LoadDoc`), `common/shim-base.js`, `seanime-shim.js`, `seanime/ts-strip.js` only for a TypeScript extension, then
`__seanimeShim.load(entryJSON, code)`.
`__seanimeShim.parseManifest(text, manifestUrl)` first says what an extension is: `{kind (manga, stream, torrent,
plugin, unknown), context (manga, media, null), supported, reason, payloadUrl (resolved), settings rows}`.
- `onlinestream-provider` sets `__mediaExtension`: an anime source driven through `__mediaRuntime` as usual.
  Episodes are `seanime-episode:<json>` URLs; `getVideoSources` asks every `episodeServers` entry and leaves failing
  servers out (an error only when none answers). A `dub` toggle is added when `supportsDub`; `userConfig` fields
  are the settings rows (`$getUserPreference` reads `__settings[__SOURCE_ID]`).
- `anime-torrent-provider` sets `__seanimeRuntime`, the same protocol, query and `{offers, skipped}` shape as
  `__hayaseRuntime` (`test`, `single`, `batch`, `movie`, `latest`); `smartSearch` is used when `canSmartSearch`.
  It plugs into the torrent list exactly like Hayase sources. Smart search gets `anidbAID`/`anidbEID`, filled from
  ani.zip like Hayase's when the app sends none.
- TypeScript payloads run: `ts-strip.js` (sucrase's `typescript` transform) removes types, interfaces, type
  aliases, generics, `as`/`!`/`satisfies`, `declare`, access modifiers and parameter properties, turns enums into
  objects, and lowers class fields, optional chaining and `??` to ES2017. A payload it cannot parse fails in words
  ("could not be converted to JavaScript").
- Not run, said in words: plugins, Go extensions, and the CryptoJS, `$torrentUtils` and ChromeDP
  helpers (ChromeDP would need a new `__mediaHost.webview`; confirm with a real provider before adding it).

### IReader JS (novel context)

Load order in a novel engine context (the one LNReader plugins use): `prelude.js`, `vendor.js`, `runtime.js`, then
`ireader-shim.js`. `__ireaderShim.parseIndex(text, indexUrl)` reads an IReader `index.min.json` (Mihon-style
entries): entries with a `js` bundle run here (`jsUrl`, and `runtimeUrl` = `js/runtime.js` next to it), APK/JAR-only
entries say they need the JVM host. `__ireaderShim.load(entryJSON, runtimeCode, sourceCode)` runs the shared
runtime and the source, finds `initSource` and `SourceBridge` (anywhere in the Kotlin/JS module objects), calls
`initSource` with a fetch-based HTTP client, and loads an LNReader-shaped plugin into `__novelRuntime`
(`popularNovels` = an empty search, `searchNovels`, `parseNovel`, `parseChapter`; text pages become escaped `<p>`
paragraphs, image pages `<img>`). Nothing new from the host. The bridge calls follow IReader's published plan for
JavaScript sources and are `confirm` until checked against a real bundle.

### Mana book sources (novel context)

Mana's book sources answer `getChapterData` with `{document: HttpResponse}` (a downloaded HTML, text, EPUB or PDF
file) instead of `{pages}`. A Mana `sources.json` entry does not say what a source holds, so the app decides at
install from the code it downloaded: `__manaShim.isDocumentSource(code)` (an object key `document`: `{document:`,
`, "document" :`, also minified) means a book source, installed in Novels as plugin `mana.<source id>`; any other
source installs in the manga context as before. Each app has the same rule natively (`ManaBundle.isDocumentSource`,
`ManaBooks.isDocumentSource`, `mana::is_document_source`), held to the `install` cases of `mana/cases.json`.

The stored plugin script is a marker line `//yorin-shim:mana` and `{"entry": "<{source, repoUrl} JSON>", "code":
"<bundle>"}` (Flutter, iOS, desktop; Android keeps the bundle as the script and the entry in `mana.json` next to it).
Load order in a novel engine context: `prelude.js`, `vendor.js`, `runtime.js`, `common/shim-base.js`,
`mana-shim.js`, then `__manaShim.loadNovel(entryJSON, code)`, which returns what `__novelRuntime.load` returns. The
shim's HTTP bridge, stores and adapter are the manga ones on the novel host: requests through the runtime's `fetch`
(so its site-check detection applies), state in the plugin storage under `shim.<key>` (secure keys too), no WebView
(`WebViewPage` fails in words). The plugin: `popularNovels` (the popular sort; `showLatestNovels` the latest sort,
else popular), `searchNovels`, `parseNovel` (details, chapters oldest first, chapter paths
`<encoded content id>/<encoded chapter id>`), `parseChapter`: an HTML document gives its `<body>` without scripts
and styles, a text document escaped `<p>` paragraphs (one per blank-line block, single breaks as `<br>`), image
pages `<img>`. EPUB and PDF documents are refused in words for now.

## What each app must do for step 3 and 5

1. Bundle `common/*.js`, the five new shims and `shims.sha256`; pin-check them like step 2.
2. Run `paperback/`, `mana/`, `suwatte/`, `seanime/` and `ireader/` `cases.json` in the platform's real contexts
   (same semantics as `test/run.mjs`).
3. Add the host pieces above (keychain prefixes, webview `html`, optional manga timers, the four new invoke calls in
   the source settings screen and the Cloudflare sheet), then flip the format's status in `format-links.json`.

## JVM shims

A JVM shim is one small Kotlin library (its own Gradle module, no Android UI), built to a jar and a dex and shipped
with the extension runtime: Android loads the dex in the app, the iOS embedded JVM and Yorin Server load the jar
from the extension host's `extension-host/` folder (`docs/ios-on-device-extensions.md`). The same bytes on every
platform; its fixtures are JSON descriptions plus pages, never a real APK.

### Tsundoku (`contracts/fixtures/sources/tsundoku/`)

Tsundoku extensions are Mihon extension APKs (same manifest feature `tachiyomi.extension`, same `.class` metadata
and lib versions) whose sources add `isNovelSource` and `fetchPageText(page)`. No shim library is needed: the change
is in the Mihon loader. What platform agents implement (spec; fixtures in `cases.json` + `example-extension.json`):

- **Android** (`apps/android/app/src/main/java/eu/kanade/tachiyomi/extension/util/ExtensionLoader.kt`,
  `loadExtension`, after the sources are created): for each source, read `isNovelSource` by reflection (Kotlin getter
  `isNovelSource()` or `getIsNovelSource()`; absent = false). True and a `fetchPageText` method (`(Page)` or the
  suspend form `(Page, Continuation)`) → wrap it as a novel source and register it with the Novels source manager,
  not the manga one; true without `fetchPageText` → that source is not loaded, with the reason in `cases.json`.
  Chapters come from the normal `getChapterList`/`getPageList`; each page's text from `fetchPageText`, HTML through
  the novel block rules (`contracts/fixtures/novels/blocks`), plain text one `p` per blank-line block. The novel
  keeps the source's own `id`. `ExtensionSupport` lib-version rules are unchanged.
- **iOS JVM host and Yorin Server** (the shared Kotlin extension host, reached from
  `apps/ios/App/LocalExtensions/LocalExtensionJVM.swift` via `call(method, json)`): the same check when listing
  sources; `sources` reports `"novel": true` for them, and a new call `pageText` (`{sourceId, page}` → `{text}`)
  returns `fetchPageText`'s result. The iOS app lists novel sources under Novels and reads pages with `pageText`.
- **Flutter**: Android side uses the Android loader rule above through its extension plugin; iOS side the JVM host's
  `novel` flag and `pageText`.
- **Desktop**: through Yorin Server's `novel` flag and `pageText`.

### The step 4 host library (`apps/android/source-hosts`)

Kotatsu, Shosetsu and IReader share one plain-JVM Gradle module, `:source-hosts` in `apps/android` (no Android
classes), so the Android app depends on it directly and the shared Kotlin extension host (the iOS embedded JVM,
Yorin Server) takes the same jar. Every format maps onto two hosted interfaces (`app.yorin.sourcehosts`):

- `HostedMangaSource` (`popular`, `latest`, `search`, `details`, `chapters` newest first, `pages`, `imageUrl`),
  field for field Mihon's `SManga`/`SChapter`/`Page`: the app wraps it as a `CatalogueSource` and lists it under
  Manga like an extension source.
- `HostedNovelSource` (`popular`, `search`, `details` with chapters oldest first, `chapterText` as HTML), the Novels
  runtime's LNReader-shaped `NovelItem`/`SourceNovel`/`PluginChapter`: it joins Novels like an LNReader plugin or a
  Tsundoku source, and the reader turns the HTML into blocks (`contracts/fixtures/novels/blocks`).
- `HostedSourceInfo` (`id`, `name`, `lang`, `format`, `section`, `supportsLatest`, `supportsSearch`, `baseUrl`) and
  `NotLoaded(name, reason)` for what cannot run, in words. `SourceIds.of(format, key)` is Mihon's id rule (MD5, first
  8 bytes, big-endian, sign bit cleared) over `"<format>/<key>"`.

The host provides what extensions link against at run time: OkHttp, Jsoup, kotlinx-coroutines, luaj, Ktor (OkHttp
engine) and Ksoup. HTTP always goes through the app's own `OkHttpClient` (cookies, Cloudflare, user agent, network
guard). Fixtures: `contracts/fixtures/sources/{kotatsu,shosetsu,ireader}/cases.json`; JVM tests
`./gradlew :source-hosts:test` (`KotatsuFixtureTest`, `ShosetsuFixtureTest`, `IReaderFixtureTest`). Everything is
written fresh from each format's public API and docs; `confirm` marks shapes to check against a user's own
extension locally before the format ships (never committed). No other app's code is copied, in particular none
of kotatsu-parsers or Shosetsu's kotlin-lib (GPL-3.0); luaj is MIT, Ktor and Ksoup Apache-2.0.

### Kotatsu (`contracts/fixtures/sources/kotatsu/`)

A user adds a parser JAR (`.jar` link, `format-links.json` rule 3). The host declares the parser API fresh
(`org.koitharu.kotatsu.parsers`: `MangaLoaderContext`, `MangaParser`, `@MangaSourceParser`, the models,
`MangaSourceConfig`/`ConfigKey`) and implements `MangaLoaderContext` (`YorinMangaLoaderContext`: the app's client
with the parser as its interceptor and the user agent added, the cookie jar, settings, Base64, locales,
`evaluateJs` through the hidden WebView). Loading (`KotatsuHost.loadJar`, `ExtensionClassLoader`):
- classes the JAR contains are defined from the JAR (child first), so a whole parsers library brings its own API;
  the bridge package (`app.yorin.sourcehosts.kotatsu.bridge`) is defined again inside the JAR's loader, so it links
  against whichever API the JAR runs on. A JAR with only parsers links against the host's declaration.
- parsers are found by `@MangaSourceParser` (name, title, locale) on a class with a `(MangaLoaderContext)`
  constructor (`confirm`). `NOVEL` parsers and others are `NotLoaded` with a reason.
- ids: `SourceIds.of("kotatsu", <name>)`; lang is the locale or `all`. Paging is by offset: page n starts after
  (n - 1) times page 1's size, an empty page is the end. Latest is `UPDATED`; search uses `RELEVANCE`, else
  `POPULARITY`. States: ONGOING 1, FINISHED 2, ABANDONED 5, PAUSED 6, else 0. Pages come back with `imageUrl` null
  and `imageUrl()` calls `getPageUrl`.

What each app wires:
- **Android:** a JAR needs dex code on Android. Accept a dexed JAR or APK (`classes.dex` inside) and load it with a
  `DexClassLoader` that is child first for the JAR's classes, with the bridge shipped as its own small dex
  (`source-hosts` bridge package, built with d8 at app build time) on the same loader's path, because Android
  cannot define classes from bytes the way `ExtensionClassLoader` rebinds them. A plain-class JAR is converted with
  D8 on the device (r8 library) or refused in words; pick one before shipping. Wrap each `HostedMangaSource` as a
  `CatalogueSource` (id, name, lang from `info`), register it with the manga source manager, show it in the Add
  sheet and source health, and flip `formats.kotatsu.status.android`.
- **Shared Kotlin host (iOS JVM, Yorin Server, so desktop and the new app's iOS side):** `KotatsuHost.loadJar` as is;
  the JVM host also needs `org.json` on its classpath (Android has it built in, so it is not a module dependency).
  Expose the hosted calls through `call(method, json)` (`sources` with `format: "kotatsu"`, then the usual
  `popular`, `latest`, `search`, `details`, `chapters`, `pages`, `image`).

### Shosetsu (`contracts/fixtures/sources/shosetsu/`)

A Shosetsu repository (`shosetsu://` link, or an `index.json` with `scripts` and `libraries`) lists Lua scripts at
`src/<lang>/<fileName>.lua` and libraries at `lib/<name>.lua` (`ShosetsuRepoParser`, layout `confirm`).
`ShosetsuHost.load(script, client, libraries, lang)` runs the script on luaj and reads the table it returns:
`id`, `name`, `baseURL`, `imageURL`, `chapterType`, `hasSearch`, `isSearchIncrementing`, `listings`
(`Listing(name, isIncrementing, fn)`), `search(data)`, `parseNovel(url, loadChapters)`, `getPassage(url)`.
- Globals, written fresh from the extension docs: `GET`, `POST`, `Request`, `RequestDocument`, `GETDocument`,
  `Document`, `HeadersBuilder`, `FormBodyBuilder`, `MediaType`, `RequestBody`, `DEFAULT_HEADERS`; `Novel`,
  `NovelInfo`, `NovelChapter` (tables; older scripts that call setters are `confirm`); `map`, `filter`, `first`,
  `flatten`, `map2flat` over Lua tables and Jsoup lists; `QUERY` = 0, `PAGE` = 1 (`confirm`); `ChapterType`
  (STRING, HTML, EPUB, PDF, MARKDOWN) and `NovelStatus` (PUBLISHING, COMPLETED, PAUSED, UNKNOWN); `require(name)`
  answered from the repository's libraries. Jsoup objects are Java userdata (`doc:select(...)`, `e:attr(...)`).
- Sandbox: no `io`, `debug`, `luajava`, `dofile`, `loadfile`; `os` keeps only `time`, `date`, `clock`, `difftime`.
  One Lua state per extension, one call at a time, on the IO dispatcher.
- Results: the first listing is popular; non-incrementing lists and searches have no page 2 (nothing fetched);
  chapters sorted by `order`; HTML chapters as is, STRING chapters one `<p>` per blank-line block, EPUB/PDF/Markdown
  refused in words. A script without `parseNovel`/`getPassage` or `id` is `NotLoaded`. id `SourceIds.of("shosetsu",
  "<id>")`.

What each app wires:
- **Android:** a Shosetsu repository store next to the Novels repositories (fetch `index.json`, install a script and
  the libraries it needs, check `md5` when given), a `HostedNovelSource` → Novels adapter in
  `mihon.feature.novels` beside `NovelSourceManager`, the `shosetsu://` deep link to the Add sheet, source health;
  flip `formats.shosetsu.status.android`.
- **Shared Kotlin host:** the same `ShosetsuHost`; `call` gains `novel` sources (`"novel": true`, as for Tsundoku)
  with `novelPopular`, `novelSearch`, `novelDetails`, `pageText`, so iOS, desktop and the new app list them under
  Novels.

### IReader (`contracts/fixtures/sources/ireader/`)

IReader extensions are APKs (and JARs for desktop) whose sources are compiled against IReader's source API, which
the app provides at run time, like Mihon's extensions-lib. The host declares it fresh (`ireader.core.source`:
`Source`, `CatalogSource`, `HttpSource`, `Dependencies`; `ireader.core.source.model`: `MangaInfo`, `ChapterInfo`,
`MangasPageInfo`, `Page` (`Text`, `ImageUrl`, `PageUrl`), `Listing`, `Filter` with `Filter.Title` for search,
`Command`; `ireader.core.http.HttpClientsInterface`; `ireader.core.prefs.PreferenceStore`), all `confirm`.
`IReaderHost.load(loader, sourceClasses, environment)` creates each source class (constructor `(Dependencies)` or
none) with Ktor on the app's OkHttp client and the source's preference store; `loadJar` loads a JAR with the
`ireader.core.` package always from the host.
- popular is the first listing; search `getMangaList([Filter.Title(query)], page)` when `getFilters()` has a
  `Title`; details are `getMangaDetails` then `getChapterList` (as the source orders them); chapter text is the `Text`
  pages as escaped `<p>` paragraphs (image-only chapters are refused in words). Status numbers are Mihon's, shown as
  LNReader's words. Sources keep their own `id`. Missing or failing classes are `NotLoaded` with a reason.

What each app wires:
- **Android:** detect IReader extension APKs (the manifest feature and the source-class metadata in
  `example-extension.json`, `confirm`), load them with a `DexClassLoader` whose parent is the app (so
  `ireader.core.*`, Ktor and Ksoup come from `source-hosts`), call `IReaderHost.load`, and register the sources with
  Novels; the IReader repository index (`format-links.json`: Mihon-style entries with `jar` or `IReader:` names);
  flip `formats.ireader.status.android`. IReader JS bundles are step 3 (JS host), not this library.
- **Shared Kotlin host:** `IReaderHost.loadJar` with the extension's JAR (or the APK after dex2jar, as for Mihon),
  exposed through the same `novel` calls as Shosetsu.

## What each app must do for step 2

1. Bundle `sora-shim.js`, `hayase-shim.js` and `shims.sha256` with the media prelude; pin-check them.
2. Run `contracts/fixtures/sources/sora/cases.json` and `hayase/cases.json` in the platform's real JS context
   (same semantics as `test/run.mjs`: routes, `before`, `equals`, `error.contains`, `requests`), and
   `tsundoku/cases.json` in its loader tests.
3. Implement `detectFormat` (`format-links.json`, rules 1–5) next to `detectLink`, and flip its own `formats.*.status`
   entries to `works` in the change that lands each format. Until then the status is `missing` and the Add sheet
   shows the `message`.
