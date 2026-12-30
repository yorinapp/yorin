# Extension host fixtures

Golden cases for the pure rules of the Kotlin extension host that runs Mihon (manga) and Aniyomi (anime)
extensions: the one shared by Yorin Server and the iPhone runtime (`docs/ios-on-device-extensions.md`, "Logic"; `docs/yorin-server.md`). This folder is
a contract: every host must pass every file here, and a change to a rule changes the fixture first (skill
`yorin:contract-change`). Old answers keep their meaning; add cases and fields, never repurpose one.

Android is the reference, since it runs these extensions natively; its tests are
`apps/android/data/src/test/java/mihon/data/extension/host/ExtensionHostFixturesTest.kt` (run with
`./gradlew :data:testDebugUnitTest` in `apps/android`). The rules live in `mihon.data.extension.host` in the
`data` module: `ExtensionIndex` (used by `ExtensionStoreService`), `ExtensionSupport` (used by `ExtensionLoader`,
`AniyomiExtensionLoader` and `TrustExtension`), `ExtensionFamily`, `FilterJson` and `AniyomiStremio` (both new;
Android runs Aniyomi sources natively and never needed their JSON or Stremio forms), plus Mihon's own
`HttpSource.generateId` for ids. `AniyomiStremioFixturesTest` there reads `aniyomi-stremio.json`.

The shared Kotlin host (yorin-server `extension-host`, run by Yorin Server and the iPhone runtime) copies this folder
into its test resources and passes every file. Desktop runs Mihon extensions only through Yorin Server. iOS also
reads `redirects.json` (MangaCore `RepositoryRedirects`).

All data is synthetic: `example.org` addresses, "Example ..." names, made-up signing keys. Never put a real
repository, extension or key here. Int64 source ids are strings, since they exceed 2^53.

## `repo-index.json`: reading a repository

Each file has `rules` (the prose rules) and cases. `body` is the exact text the address answered, as a string, so
large ids keep every digit.

- `index`: `{ name, url, body, expect }`, what an address the user added answers. `expect.kind` is `store` (with
  `store`, and `extensions` when the index carries them inline), `follow` (a legacy `repo.json` whose `index_v2`
  names the store to read instead), `legacyList` (an `index.min.json` list; the store is the `repo.json` at
  `repoUrl`) or `error`.
- `extensions`: `{ name, store, url, body, expect }`, the extensions of a known store from its list: the legacy
  `index.min.json` (current form with `sources[]`, and the older form without), or a store's separate list.

The formats: legacy `repo.json` (`meta.name`, `shortName`, `website`, `signingKeyFingerprint`, optional
`index_v2`); legacy `index.min.json` (an array of `name`, `pkg`, `apk`, `lang`, `code`, `version`, `nsfw` and,
in its current form, `sources[]` with `id`, `name`, `lang`, `baseUrl`); and the store index (`name`,
`badgeLabel`, `signingKey`, `contact`, and `extensionList` inline or `extensionListUrl`). The store index and its
list also come as protobuf (`index_v2`, below), pinned in `repo-index-v2.json`.

### Families: Mihon and Aniyomi extensions

Aniyomi repositories use the same formats. `familyRules` gives the rules; `families` holds `{ name, pkg,
libVersion, expect }` with `expect` `manga` or `anime` (Aniyomi's package prefix `eu.kanade.tachiyomi.animeextension.`,
or a lib of 10 or more); `animeExtensions` holds cases like `extensions` whose expected extensions also carry
`family`, and whose legacy names lose `Aniyomi: `. Readers that predate them skip these keys, and the earlier cases
are unchanged.

## `repo-index-v2.json` and `index-v2/`: the protobuf store (`index.pb`)

Since Mihon 0.20.1 a repository's `repo.json` names its store in `index_v2`, usually `<repo>/index.pb`: a
gzip-compressed protobuf store index. The old `index.min.json` may then be a stub of placeholder entries asking for
a newer app, so a reader that stops at the JSON list sees only the stub. `index.pb` is Mihon's format (Aniyomi is
told apart by its own signs, `contracts/fixtures/sources`).

`make-index-v2.py` writes the files in `index-v2/` and `repo-index-v2.json` by encoding the JSON bodies of
`repo-index.json` as protobuf, so both forms decode to the same answers (`sameAs` names the JSON case). Edit the
script, then run `python3 -I contracts/fixtures/extension-host/make-index-v2.py`; its output is deterministic. Cases
have `index` and `extensions` like `repo-index.json`, with `file` (the bytes) in place of `body`. The rules: gunzip
when the body starts `1f 8b`; then `[` or `{` is JSON, anything else protobuf; unknown fields are skipped.

Besides the Kotlin readers, the apps decode `index.pb` themselves to recognise, name and count a repository that
publishes only this file (GitHub pages and raw folders are probed for it; the extensions still run in the host). Each
passes the `index` and `extensions` cases here (the gzipped JSON case is refused, as JSON is read elsewhere): MangaCore
`MihonStoreIndex` (`MihonStoreIndexTests`), Flutter `lib/features/sources/mihon_store_index.dart`
(`test/features/sources/mihon_store_index_test.dart`) and desktop `crates/yorin-server-host/src/mihon_index.rs`.

### The index_v2 schema

From Mihon's `data/src/main/java/mihon/data/extension/model/NetworkExtensionStore.kt` (kotlinx-serialization
`@ProtoNumber`), read at mihonapp/mihon commit `2cf5477dd03632af1ba30b5a1a5da0dfaedb8637` (2026-12-12; Apache-2.0).
Reading and fallbacks: `data/src/main/java/mihon/data/extension/service/ExtensionStoreService.kt` there. Strings
and messages are wire type 2, the others varints (wire type 0); `int64` is a plain varint (negative ids take ten
bytes).

| Message | Field | # | Type |
| --- | --- | --- | --- |
| `NetworkExtensionStore` | `name` | 1 | string |
| | `badgeLabel` | 2 | string |
| | `signingKey` | 3 | string (SHA-256 of the signing certificate, hex) |
| | `contact` | 4 | `Contact` |
| | `iconUrl` | 5 | string, optional |
| | `extensionList` | 101 | `ExtensionList`, optional (inline) |
| | `extensionListUrl` | 102 | string, optional (the list elsewhere, JSON or protobuf, gzip or not) |
| `Contact` | `website` | 1 | string |
| | `discord` | 2 | string, optional |
| `ExtensionList` | `extensions` | 1 | repeated `Extension` |
| `Extension` | `name` | 1 | string |
| | `packageName` | 2 | string |
| | `resources` | 3 | `Resources` |
| | `extensionLib` | 4 | string (`"1.6"`) |
| | `versionCode` | 5 | int64 |
| | `versionName` | 6 | string |
| | `contentWarning` | 7 | enum `ContentWarning` |
| | `sources` | 8 | repeated `Source` |
| `Resources` | `apkUrl` | 1 | string |
| | `iconUrl` | 2 | string |
| `Source` | `id` | 1 | int64 |
| | `name` | 2 | string |
| | `language` | 3 | string |
| | `homeUrl` | 4 | string, default `""` |
| | `mirrorUrls` | 5 | repeated string |
| | (`contentWarning`) | 6 | reserved: commented out upstream, skip it |
| | `message` | 7 | string, optional |
| `ContentWarning` | `UNSPECIFIED`, `SAFE`, `MIXED`, `NSFW` | 0-3 | in JSON also with a `CONTENT_WARNING_` prefix |

A reader written by hand treats absent scalars as their proto3 defaults (empty string, 0, `UNSPECIFIED`) and absent
repeated fields as empty, and fails on a truncated message or a known field of the wrong wire type.

## `repo-resolve.json`: a repository end to end

`{ name, url, responses, expect }`: the address the user added, what each address answers (`{status, body?, file?,
location?}`; any other address answers 404), and either `{store, packages}` (the store's `indexUrl`, `name`,
`isLegacy`, `extensionListUrl`, and its extensions' packages in order) or `{error}`. Pins that `index_v2` wins over
`index.min.json` while old repositories without it keep their JSON list, and that fetches follow `redirects.json`.
The store keeps the address asked for, not where redirects ended.

## `redirects.json`: redirects on repository and APK fetches

`{ name, from, status, location?, hop, expect }`, `expect` being `{follow: url}`, `{error}` or `{done: true}`. Up to 5
redirects, Location resolved against the answering address, never from https to http. This is for repository
indexes, extension lists and APK downloads only: an extension's own requests go through the host's `HostHttp`,
which never follows redirects (its interceptor applies OkHttp's rules and keeps cookies per hop). Read by the host,
Android (`ExtensionIndex`, `RepoRedirects`) and iOS (`RepositoryRedirects` in MangaCore).

## `source-ids.json`: Mihon's source ids

`{ name, source, lang, versionId, key, id }`. `id` is `generateId(source, lang, versionId)` from
`apps/android/source-api/src/main/kotlin/eu/kanade/tachiyomi/source/online/HttpSource.kt`; `key` is the string
hashed. These ids are what `.tachibk` backups store, so a host must match them for a backup from Android to restore
onto its sources. Cases cover case folding, versionId above 1, non-ASCII names, final sigma and no Unicode
normalisation.

## `filters.json`: a FilterList as JSON

The shape the host returns from `filters` and takes in `search`. `rules` gives the shape for each filter type
(`header`, `separator`, `text`, `checkbox`, `tristate`, `select`, `sort`, `group`).

- `encode`: `{ name, filters }`. Build the source's filters from `filters`, encode them, and get `filters` back.
- `apply`: `{ name, filters, state, expect }`. Build `filters`, apply the client's `state`, encode: `expect`. Shows
  that entries match by position and type, and which bad entries are skipped.

## `support-check.json`: which installed extensions run

`supportedLibVersions`, `reasons` (the reason codes and what they mean), `rules`, and cases `{ name, extension,
storeSigningKeys, trustedExtensions, allowedContentWarnings, expect }`. `extension` holds what the APK declares:
`pkgName`, `versionCode`, `versionName` (absent when missing), `metaData` (the manifest keys
`tachiyomix.extensionLib`, `tachiyomi.extension.class`, `tachiyomi.extension.nsfw`, `tachiyomix.contentWarning`, or
null) and its `signatures` (SHA-256 fingerprints). `expect` is `{ supported, reason, libVersion, contentWarning }`;
`reason` is one of `ok`, `malformed`, `unsupportedLibVersion`, `unsigned`, `untrusted`, `filtered`, and the order
of the checks is part of the contract.

Aniyomi extensions: `supportedAnimeLibVersions` (14, 16, 17), `animeRules`, and `familyCases`, which are cases as
above whose `extension` also has `features` (the APK's `<uses-feature>` names) and whose `expect` also has `family`.
The feature gives the kind (`tachiyomi.extension` manga, `tachiyomi.animeextension` anime, both manga, neither: not
an extension, `expect` is then `{ family: null }` only); each kind reads its own keys (`aniyomix.extensionLib`, an
integer, `tachiyomi.animeextension.class`, `tachiyomi.animeextension.nsfw`, `aniyomix.contentWarning`) and is
checked by the same rules in the same order against its own lib versions.

## `aniyomi-stremio.json`: Aniyomi extensions as Stremio add-ons

How each installed Aniyomi extension becomes a Stremio add-on, so every app that speaks Stremio add-ons uses them
with no new screen (Yorin Server's `AniyomiAddons`, Android's `AniyomiStremio`). `rules` gives the mapping in prose;
`pkg` is the example package.

- `ids`: `encode` `{ name, pkg, sourceId, url, id }` and `decode` `{ name, pkg, id, expect }` (`{sourceId, url}` or
  null) for `aniyomi:<pkg>:<sourceId>:<base64url url>`.
- `languages`: `{ label, code }`, a subtitle track's language as Stremio's three-letter code.
- `skip`: `{ name, skip, firstPageSize, page }`, a catalog's `skip` as the extension's page.
- `replies`: `{ name, installed, path, query?, calls, expect }`. Run a fresh add-on against a fake host that answers
  `installed` with `installed` (any number of times) and every other call with the next entry of `calls`
  (`{ method, args, result }` or `{ method, args, error: {code, message} }`): the method and the exact args must
  match, in order, and none may be left over. A GET of `path` (after `aniyomi/`, already percent-decoded) with the
  query string values `query` answers `expect` `{ status, body }`, the body compared as JSON. These pin the
  manifest, catalogs (skip to page, search), meta (episodes as videos), streams (headers as
  `behaviorHints.proxyHeaders.request`, subtitles), the subtitles resource and the errors.
