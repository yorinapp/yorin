# Stremio import fixtures

Golden cases for the pure logic of "Import from Stremio" (`docs/stremio-import.md`, "Logic"): reading Stremio's
library items, decoding its watched bitfield, merging into Yorin, and choosing which add-ons to add. This folder is a
contract: every platform (iOS MangaKit, Android, desktop `yorin-stremio`) must pass every file here, and a change to
a rule changes the fixture first (skill `yorin:contract-change`). Old answers keep their meaning; add cases and
fields, never repurpose one.

Each file has `rules` (the rules in prose, the authority with the cases) and `cases` of `{ name, ..., expect }`.
Network calls (link code, `getUser`, `datastoreGet`/`datastoreMeta`, `addonCollectionGet`, `logout`) are not
pinned here.

All data is synthetic: made-up `tt90001xx` / `kitsu:90000xx` ids, "Example ..." titles, `example.org` addresses
and add-on URLs, and a made-up token. Never put a real account, a title list from a real account, a real add-on URL
or a real key here. The only real identifier is Cinemeta's manifest id `com.linvo.cinemeta`, which the rules name.

## Who reads it

- Android (first): `apps/android/app/src/test/java/mihon/feature/media/stremio/importer/StremioImportFixturesTest.kt`
  against `mihon.feature.media.stremio.importer.StremioImportRules` (no UI, no network). The folder is passed as
  the system property `yorin.stremioImport.fixtures` and a Gradle test input (`apps/android/app/build.gradle.kts`).
  Run `./gradlew :app:testDebugUnitTest --tests 'mihon.feature.media.stremio.importer.*'` in `apps/android`.
- iOS (MangaKit) and desktop (`yorin-stremio` crate) implement the same rules in their own steps of the plan and
  add this folder to their tests then.

## `library-items.json`: library items

One `datastoreGet` (`collection: "libraryItem"`) item per case, with every field Stremio sends (`_id`, `name`,
`type`, `poster`, `posterShape`, `removed`, `temp`, `_ctime`, `_mtime`, `year`, `logo`, `background`, `state` with
`lastWatched`, `timeWatched`, `timeOffset`, `overallTimeWatched`, `timesWatched`, `flaggedWatched`, `duration`,
`video_id`, `watched`, `noNotif`, `season`, `episode`, and `behaviorHints`). `expect.class` is `library`,
`history` (only in Continue watching) or `skip` with a `reason`: `malformed`, `otherType`, `removed`,
`unknownId`, `unsupportedType`, `noProgress`; the order of the checks is part of the contract. Library and history
items carry the mapped `entry`: `kind` (`movie`, `series`, `anime` for `kitsu:` ids), `stremioUrl` (`movie/tt…`,
`series/tt…`), the ids, title, year, poster, times in milliseconds, `watched` for movies, the raw `watchedField`
for series and the `resume` point. `summary` holds the counts the preview shows for this set of items.

## `watched-bitfield.json`: watched episodes

`{ watched, videos, expectSorted, expectWatched }`. `videos` is a series' video list as Cinemeta gives it
(unsorted, with `season`, `episode`, `released`, some missing); `expectSorted` is Stremio's order; `expectWatched`
the watched ids in that order, `[]` when nothing is watched and `null` for a malformed field. Cases cover the
3-part and 5-part (`tt…:s:e`, `kitsu:…:e`) anchors, lists shifted by new or removed episodes, a missing anchor,
bits beyond the list, least-significant-bit-first order, season 0 specials sorting first, missing episode or release
date, anchor length 0 and malformed fields.

This file is written by `generate.py` (Python standard library only: `python3 generate.py` in this folder). It makes
the blobs with real zlib and base64, the way Stremio serializes them, and checks each hand-written expectation
against a small reference decoder before writing; edit the cases there, not the JSON.

## `merge.json`: merging into Yorin

`{ local, imported, lastImportMtime, options, expect: { action, result } }`, Behaviour 5: a title in the library
stays where it is (categories kept), watched in either app is watched, the resume point is the one watched most
recently, nothing is un-watched or removed, and a later import only looks at items whose `_mtime` is newer than the
saved `lastImportMtime`. `options` are the preview's Library and Watch progress switches. `action` is `added`,
`updated`, `alreadyThere` (the result screen's three groups), `notChanged` or `nothingToImport`. `watermarks`
pins how `lastImportMtime` moves on.

## `addons.json`: add-ons

`{ collection, installed, expect: { add, skip } }`. `collection` is an `addonCollectionGet` result (`addons` of
`transportUrl`, `transportName`, `manifest`, `flags.official`, `flags.protected`); `installed` what Yorin already
has. Skipped: malformed entries, protected add-ons, Cinemeta, add-ons Yorin has (same manifest id or URL) and
repeats. Added ones carry `secret: true` when the URL holds a personal configuration, by the same rule as a pasted
link, so they go to the secret store.
