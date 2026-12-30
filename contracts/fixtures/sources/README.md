# Sources fixtures

Cases for the pure logic behind the Sources page (`docs/sources-page.md`). Every platform runs the same files:
MangaKit (`SourcesFixtureTests`), and later the desktop crates and the Kotlin tests. Addresses are synthetic
(`https://example.org/...`); never put a real repository or site here.

## Formats (`docs/sources-everywhere.md`)

Read by: iOS (`SourceShimFixtureTests`, `SourceFormatsFixtureTests`) and desktop (`crates/yorin-media-src/tests/shims.rs`, `src/lib/sources/formats.test.ts`); each other app adds them as it lands the plan's steps (`contracts/source-shims/README.md`).

| Path | What it pins |
| --- | --- |
| `format-links.json` | `detectFormat(url, fetched?)`: deep links and repository shapes of every format, and the per-app status table ("Works on this device", or the words shown instead) |
| `sora/` | the Sora shim: an example module in normal and async mode, its pages, `cases.json` |
| `hayase/` | the Hayase shim: a v2 and a v1 manifest, example torrent, subtitle, web-seed and Usenet extensions, `cases.json` |
| `tsundoku/` | the Mihon loader's novel routing: a described example extension (no APK), its pages, `cases.json` |
| `paperback/` | the Paperback shim: an example 0.9 and 0.8 source with `versioning.json`, pages, `cases.json` (discover, search, details, chapters, pages, WebView, Cloudflare, settings) |
| `mana/` | the Mana shim: an example `sources.json` and source, pages, `cases.json` |
| `suwatte/` | the Suwatte shim: an example `runners.json`, runner and a runner needing a missing module, pages, `cases.json` |
| `seanime/` | the Seanime shim: example manga, online-streaming and torrent providers with manifests, refused kinds, pages, `cases.json` |
| `ireader/` | IReader, one repository format (a Mihon-style `index.min.json` whose entries carry `js`, `apk`, `jar`): the JS shim's example index, shared runtime and source, pages and `cases.json`; the JVM adapter's example source (`source/*.kt`), described extension (`example-extension.json`), pages and `jvm-cases.json` |
| `kotatsu/` | the Kotatsu `MangaLoaderContext` shim: an example parser (`parser/*.kt`), its pages, `cases.json` (loader, list/search/details/chapters/pages/imageUrl) |
| `shosetsu/` | the Shosetsu Lua runner: an example repository (`repo/`: index, script, library, a broken script), its pages, `cases.json` |

Reference checks: `node contracts/source-shims/test/run.mjs` and `node contracts/source-shims/test/format-links.mjs`;
the JVM formats run in `apps/android` with `./gradlew :source-hosts:test`.

## Resilience (`resilience/`)

Bot checks, block pages, rate limits and empty lists: `classify`, `challengeSolved`, the per-host challenge gate and
rate-limit pause, `listState`. Rules and reference check in `resilience/README.md`; no platform runner yet.

## `detect-cases.json`: `detectLink(url, fetched?) -> kind`

`{ name, url, fetched?, expect, apk? }`. `fetched` is what the link answered, as text (JSON or XML); absent means
the address alone decides. The body wins over the address. `expect` is one of:

`mangaRepo`, `aidokuList`, `mediaRepo`, `novelRepo`, `nuvioRepo`, `skystreamRepo`, `stremioAddon`,
`jellyfinServer`, `opdsServer`, `suwayomiServer`, `unsupported` (Aniyomi or Mihon extensions), `unknown`.

`apk` is on every `unsupported` case: `mihon` (manga extensions: Android runs them, desktop and iOS through Yorin
Server or a Suwayomi server) or `aniyomi` (anime extensions). A link is `aniyomi` only by Aniyomi's own signs: a
code-hosting repository named after Aniyomi (the second path part contains `aniyomi`), or an anime extension
package in the body (`animeextension` in a `pkg` or `packageName`). Everything else `unsupported` is `mihon`, in
particular `index.pb` and a `repo.json` with `index_v2`: since Mihon 0.20.1 that is Mihon's protobuf store index
(`contracts/fixtures/extension-host/README.md`, "The index_v2 schema"). A reader that has the bytes of a gzipped
`index.pb` may look inside for anime packages too.

Rules, in order:
1. `stremio://` is an add-on; `cloudstreamrepo:` is a SkyStream repo; anything that is not an http(s) link with a
   host is `unknown`.
2. An APK repository address (`index.pb`, or a repository named after Aniyomi) is `unsupported`.
3. With a body: XML with an Atom `feed` and OPDS is `opdsServer`. A JSON array is `unsupported` (`pkg` and `apk`),
   `mediaRepo` (`kind: "media"`), `mangaRepo` (`pkg` and `file`), `skystreamRepo` (`internalName`, `packageName`
   or `apiVersion`), or `novelRepo` (`id`, `url` and `site`). A JSON object is `nuvioRepo` (`scrapers`),
   `unsupported` (a Mihon `repo.json`: `index_v2`, or `meta` with `signingKeyFingerprint`; a store index:
   `signingKey` with `extensionList` or `extensionListUrl`), `skystreamRepo` (`pluginLists`), `aidokuList` (`sources` with `downloadURL`; an empty `sources` too) or
   `mediaRepo` (`sources` with a script address), `stremioAddon` (`id`, `version`, `name` and `resources` or
   `catalogs`), `jellyfinServer` (`ProductName` Jellyfin or Emby, or `ServerName`, `Id` and `Version`),
   `opdsServer` (`publications`, `navigation`, or `metadata` and `links`) or `suwayomiServer` (`name` says
   Suwayomi). Anything else falls through to the address.
4. By address: the last path part `manifest.json` (add-on), `index.min.json` (Aidoku), `media.json`, `repo.json`
   (SkyStream), `plugins.json` or `plugins.min.json` (novels), `index.json` (manga); `.cs3` or `.sky`; a path with `/opds`; port 4567 or
   `/api/graphql` (Suwayomi); port 8096 or 8920, or a host naming Jellyfin or Emby. Otherwise `unknown`.

## `group-cases.json`: `groupAvailable(sources, languages, order?) -> sections`

`{ name, languages, order?, sources, expect: { leftOut, total, sections } }`.
- Installed sources are skipped; sources with `runnable: false` are left out and counted in `leftOut`.
- Sections: the user's languages first, in their order (open), then the others by size (largest first, then code;
  folded). A picked language with nothing on offer has no section. Language codes compare without case; `multi`,
  `all` and an empty code are `all`.
- Inside a section: `popular` order lists popular first, `az` ignores popularity, `newest` lists the most recently
  updated first; ties by name (lowercased, by code unit), then ID.
- `visible` is 5 for an open section (or fewer), 0 for a folded one; `more` is `count - visible`; `ticked` are the
  popular sources of open sections (the pre-ticked ones in the Add sheet).

## `language-groups.json`: one row per source

Which sources are one source in several languages, which show, which one a row opens, and the settings behind it
(`source_languages`, `sources_show_every_language`). Rules in the file's `about`. MangaKit:
`SourceLanguageGroupsTests`.

## `aidoku/`: the Aidoku runtime

An example source written for the tests (WebAssembly from WAT, no third-party source), and what every app must get
from it. `example.aix` is the package (`Payload/source.json`, `main.wasm`, `settings.json`, `filters.json`);
`list.json` is a source list; `expected.json` holds the results:

- `info`: the loaded source (`id` is the app's source id from the package id, as `AixSource.appID` on iOS).
- `dynamicSettings`: what the package declares at run time (none here).
- `search` for the query `"  one piece "` (trimmed by the app): one title and a next page. `filters`, `update`
  (details and chapters, newest first, chapter names and `url` as `<manga key>\t<chapter key>`, upload dates in
  milliseconds), `pages` (the chapter's page list: `url` is the page's context, `imageUrl` its image) and
  `settings` (the screen, with `value`s).
- `latestError`: the source offers no Latest listing.
- `printed`: lines the source wrote to the log while the search ran (it reads HTML, fetches
  `https://example.invalid/data` and reads a default); the app's host answers every request with
  `body of <url>`. A host function the engine doesn't have answers -1 and logs `Unsupported host function`.
- `list`: `list.json` read at `https://example.invalid/repo/index.min.json`: paths resolved, an entry without the
  fields dropped.

Android runs it in `apps/android/aidoku-core/tests/fixture.rs` (the engine is the desktop crate, so desktop's own
tests cover the same code). `YORIN_WRITE_FIXTURE=1 cargo test --test fixture -- rebuilds` rewrites both files; read
the diff before committing it.
