# Extension host fixtures

Golden cases for the pure rules of the Kotlin extension host that runs Mihon extensions: the one shared by Yorin
Server and the iPhone runtime (`docs/ios-on-device-extensions.md`, "Logic"; `docs/yorin-server.md`). This folder is
a contract: every host must pass every file here, and a change to a rule changes the fixture first (skill
`yorin:contract-change`). Old answers keep their meaning; add cases and fields, never repurpose one.

Android is the reference, since it runs these extensions natively; its tests are
`apps/android/data/src/test/java/mihon/data/extension/host/ExtensionHostFixturesTest.kt` (run with
`./gradlew :data:testDebugUnitTest` in `apps/android`). The rules live in `mihon.data.extension.host` in the
`data` module: `ExtensionIndex` (used by `ExtensionStoreService`), `ExtensionSupport` (used by `ExtensionLoader`
and `TrustExtension`) and `FilterJson` (new; Android itself never needed a JSON form of filters), plus Mihon's own
`HttpSource.generateId` for ids.

iOS and desktop have no extension host yet, so nothing there reads these files. The iPhone runtime and Yorin
Server will run the same Kotlin host and add this folder to their tests when it lands.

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
list may also come as protobuf; those bytes are not pinned here.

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
