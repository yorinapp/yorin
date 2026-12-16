# Import from Stremio

Bring a Stremio account's library, watched episodes and resume points into Yorin, and optionally its add-ons. Asked
by a tester on 2026-12-15 ("can I log in my Stremio account so I keep my progress?"). One-way: Yorin reads, never
writes to Stremio. Sign-in uses Stremio's own link code (what Stremio's TV apps use), so the password is typed only on
stremio.com, never in Yorin.

## Behaviour

1. **Where:** next to "Import from trackers": iOS Settings › Library, Android Settings › Tracking › Import (phone and
   TV), desktop Settings › Tracking. A row "Import from Stremio".
2. **Link:** Yorin asks Stremio for a code and shows it with a QR code and "Open stremio.com" (phones and desktop
   open the link; TV shows the QR to scan with a phone). The user signs in there and confirms; Yorin polls every 2 s
   until it gets a session key, up to 10 minutes, then "The code expired" with Try again.
3. **Preview:** Yorin reads the library once and shows what it found: movies, shows, anime, how many are in progress
   and how many episodes are marked watched; titles it can't place (unknown id) are counted, not listed. Choices, all
   on by default: **Library** (titles saved in Stremio), **Watch progress** (watched episodes and resume points,
   including titles only in Stremio's Continue watching) and **Add-ons** (the account's installed add-ons).
4. **Import** runs in the background with progress; the result says what was added, what was already there and what
   was skipped, with "Show skipped".
5. **Merging never loses anything:** a title already in the library stays where it is (category, favourite); an episode
   watched in either app is watched; the resume point is the one watched most recently; nothing is un-watched or removed.
   Running the import again later only brings what changed in Stremio since the last run.
6. **Add-ons** are added like a pasted manifest link; Cinemeta and add-ons Yorin already has are skipped; links with a
   personal configuration (debrid keys in the URL) are stored the way pasted ones are today (the secret store).
7. **Signed in** state: the row shows the account's email, "Import again" and "Disconnect" (ends the session with
   Stremio and deletes the key). The key lives in the Keychain / Android Keystore / OS keyring and is never in backups
   or sync.
8. **Errors:** offline, Stremio unreachable, session ended ("Sign in again"); one bad item never stops the import.

## Layout

Boards approved by the maintainer on 2026-12-15 (YOR-15), rows "Proposed: Import from Stremio" on the Yorin UI canvas
(https://claude.ai/artifact/JHZTsy99ucpB4Vnz6fycxG): `si-iPhoneSettings`, `si-iPhoneLink`, `si-iPhonePreview`,
`si-iPhonePreviewLight`, `si-iPhoneResult`, `si-AndroidPreview`, `si-TvLink`, `si-Desktop`; copies in
`docs/design/stremio-import/`. Android accent text and the Import button use the lighter pink with dark text (4.5:1).

## Logic

Pure code with golden fixtures in `contracts/fixtures/stremio-import/` (synthetic accounts only):
- **Library items:** parse `datastoreGet` results; an item is in the library when `removed` is false, is history only
  when `removed` and `temp` are both true, and is skipped when its type is `other`. Movie watched = `timesWatched > 0`
  or `flaggedWatched == 1`; resume point = `timeOffset` of `video_id` when `timeOffset > 0`.
- **Watched bitfield:** `anchorId:anchorLength:base64(zlib(bytes))`, bits LSB first, decoded against the series' video
  list sorted by season, episode, release date (Stremio's order). Cases for a shifted list (new episodes), a missing
  anchor (all unwatched) and ids that contain colons.
- **Mapping:** `tt…` ids go through the existing tracker import path (IMDb id, Stremio url `movie/tt…` or
  `series/tt…`); `kitsu:` ids map to anime through the existing Kitsu mapping; anything else is skipped and counted.
- **Merge rules** of Behaviour 5, as cases (local vs Stremio states in, result out).

Network (not in fixtures): link code `link.stremio.com/api/v2/create` and `read`; `POST api.strem.io/api/getUser`,
`datastoreGet` (`collection: "libraryItem"`, `all: true`) the first time, then `datastoreMeta` and only changed ids;
`addonCollectionGet` for add-ons; `logout` on Disconnect.

Checked against a real test account on 2026-12-15 (key used only for the check, then signed out and deleted):
- The link code confirmed after sign-in on stremio.com (`read` answers error 101 until then). `getUser` gives `email`.
- Library items carry `year`, `logo`, `background` and `state.season`/`state.episode` besides the fields above. Only
  `removed`+`temp` both true (history) or both false (library) were seen. Ids: `tt…`, `kitsu:…`, and add-on ids of type
  `other` (skipped).
- `watched` has 3 parts (anchor without colons) or 5 (`tt…:s:e` anchor); the blob is base64 zlib (all 100 decoded).
  Decoding against Cinemeta's sorted `videos` matched Stremio's `timesWatched` for the shows checked.
- `addonCollectionGet` `{type: "AddonCollectionGet", authKey, update: true}` answers `{addons: [{transportUrl,
  transportName, manifest, flags: {official, protected}}], lastModified}`. Skip `protected` add-ons and the ones Yorin
  already has (Cinemeta among them).

## Data, backup, sync

No new tables: titles, external ids, episodes and positions go into the existing media tables, as the tracker import
does. Small settings: the account email and the last import's Stremio change times (for "only what changed"). The key
is a secret (Behaviour 7). No backup fields, no sync change: imported titles and progress then back up and sync as
usual.

## Parity

iOS, Android (phone and TV) and desktop. `docs/PARITY.md` row "Import from Stremio"; `features.ts` entry in the
Movies & TV area, "Import your Stremio library", `ios`, `android`, `tv`, `desktop` per status.

## Plan

1. Verify the API on a test account the maintainer provides (link code end to end, `addonCollectionGet` shape) and
   write the fixtures: `yorin:contracts-keeper` (opus). Main session checks the link flow by hand.
2. iOS first: `yorin:ios-dev` (sonnet), MangaKit for the pure code, the app for the screens. Check: swift test, the
   fixtures, the "Yorin Test" simulator.
3. In parallel: Android phone and TV (`yorin:android-dev`), desktop (`yorin:desktop-dev`, a `yorin-stremio` module).
   Checks: gradle tests with the fixtures, cargo test `-j 4`, desktop-check.
4. `yorin:verify` on all three; canvas Current boards updated; then a Nightly.

## Out of scope

Writing to Stremio (two-way sync), Stremio's calendar and notifications, importing local files or `other` items,
password sign-in.

## Decisions (2026-12-15)

1. Add-ons are part of the import, on by default.
2. No automatic re-import; "Import again" is manual.
3. Read-only, change-based fetches, "Not affiliated with Stremio" shown; the parser is pinned by fixtures.
4. The maintainer provides a test account for step 1.

## Sources

- stremio-core (Rust, MIT): `src/types/api/request.rs`, `response.rs`, `types/library/library_item.rs`,
  `models/link.rs`; stremio-watched-bitfield; Stremio/stremio-api-client. Read 2026-12-15.
- Existing import paths: Android `mihon/feature/media/tracking/importer/TvListImport.kt`, desktop
  `crates/yorin-track/src/import.rs`, iOS `App/Tracking/TrackerImportView.swift`.
