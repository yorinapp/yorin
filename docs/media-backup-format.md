# Media backup format

How Shiori writes anime, TV and movies into a `.tachibk`, shared by the iOS app and the Android app
(the `mihon` fork). The numbers are pinned in code in
`Packages/MangaKit/Sources/MangaData/Backup/BackupFieldPlan.swift`; Android keeps the same table.
The plan behind it is `docs/MEDIA_PLAN.md` (Data, Backups).

A `.tachibk` is gzipped protobuf, written the way kotlinx.serialization's `ProtoBuf` writes it:
varints for integers and booleans, fixed32 for `Float`, fixed64 for `Double`, length-delimited
strings and messages, repeated fields one entry per tag.

## Goals

- **Manga bytes don't change.** Fields 1, 2 and 101 are written exactly as before media existed.
  A backup with no media is byte-identical to the old encoder's output. Stock Tachiyomi, J2K and
  Mihon restore the manga and skip everything else (kotlinx ignores unknown fields).
- **Aniyomi reads the media.** Anime go in Aniyomi's own fields, so Aniyomi restores them.
- **Our extras stay out of the way.** Everything Aniyomi has no field for sits at 7700 and up.
- **Both apps import** stock Mihon backups and Aniyomi backups (current and old layout).

## Top level (`Backup`)

| Field | Content | Written | Notes |
|---|---|---|---|
| 1 | `BackupManga` (repeated) | yes | Unchanged. |
| 2 | `BackupCategory` (repeated) | yes | Manga categories. Unchanged; field 3 (id) is never written for them. |
| 100 | old source list | read only | Name in field 0, id in field 1. |
| 101 | `BackupSource` (repeated) | yes | Unchanged. |
| 106 | Mihon's `BackupExtensionRepo` (repeated) | Android only | Mihon APK extension repos, as Mihon writes them. iOS and desktop never write it and skip it on read. |
| 500 | `isLegacy` (bool) | `false`, only when 501–503 are written | Aniyomi defaults it to true. |
| 501 | `BackupAnime` (repeated) | yes | |
| 502 | `BackupCategory` (repeated) | yes | Anime categories; written with field 3 = local id. |
| 503 | `BackupAnimeSource` (repeated) | yes | 1 name, 2 source id (always written). |
| 3 / 4 / 103 | Aniyomi's old layout: anime, anime categories, anime sources | **never** | Read on import. |
| 504 / 506 | Aniyomi's extensions / custom buttons | **never** | We don't produce these types. |
| 7700 | `ShioriExtras` | when it has content | Ours. |
| 7701 | `BackupNovel` (repeated) | yes | Ours; see "Novels". |
| 7702 | `BackupCategory` (repeated) | yes | Novel categories; written with field 3 = local id. |
| 7703 | `BackupNovelSource` (repeated) | yes | 1 name, 2 source id (always written). |
| 7704 | `BackupQueueEntry` (repeated) | when the Binge queue isn't empty | Ours; see "Binge queue (7704)". |
| 7705 | `BackupCloudStreamRepo` (repeated) | Android only, with extension repos | Ours; see "CloudStream repositories (7705)". iOS and desktop never write it and skip it on read. |

**Why 3/4/103 are never written.** Aniyomi's `BackupDetector.isLegacyBackup` treats a backup as its
old layout when `isLegacy` (500, default true) is true *and* field 103 has entries; it then decodes
fields 3/4/103/104–109 with the old meanings. Writing `500 = false` and never 3/4/103 keeps Aniyomi
on the current model.

**Reading.** If 500 is `false`, only 501–503 count. Otherwise (absent or true) 3/4/103 are read as
the old layout and added in front of anything at 501–503.

## `BackupAnime` (Aniyomi)

| Field | Name | Type | We write |
|---|---|---|---|
| 1 | source | int64 | always |
| 2 | url | string | always |
| 3 | title | string | when not empty |
| 4 | artist | string | only if a decoded backup carried it (we keep no artist) |
| 5 | author | string | same as 4 |
| 6 | description | string | |
| 7 | genre | repeated string | |
| 8 | status | int | |
| 9 | thumbnailUrl | string | |
| 13 | dateAdded | int64 ms | |
| 16 | episodes | repeated `BackupEpisode` | see "Which episodes" |
| 17 | categories | repeated int64 | category **order** values (like manga) |
| 18 | tracking | repeated `BackupAnimeTracking` | |
| 100 | favorite | bool | always (Aniyomi's default is true) |
| 101 | episodeFlags | int | |
| 103 | viewer_flags | int | when not 0 |
| 104 | history | repeated `BackupAnimeHistory` | |
| 105 | updateStrategy | int (enum ordinal) | |
| 106 | lastModifiedAt | int64 | pass-through only |
| 107 | favoriteModifiedAt | int64 | pass-through only |
| 109 | version | int64 | pass-through only |
| 112 | memo | bytes | not written, not read |
| 500 | backgroundUrl | string | |
| 501 | — | — | **never** ("broken, do not use" in Aniyomi) |
| 502 | parentId | int64 | the parent season's 503 id, only if the parent is in the backup |
| 503 | id | int64 | the local row id, so 502 can point at it |
| 504 | seasonFlags | int64 | never (we hold none) |
| 505 | seasonNumber | double | when not -1 (Aniyomi's default) |
| 506 | seasonSourceOrder | int64 | never (we hold none) |
| 507 | fetchType | int (enum ordinal) | |
| **7700** | kind | int | 0 anime, 1 TV, 2 movie, 3 other; absent = anime |
| **7701** | externalIds | repeated `ExternalId { 1 provider, 2 value }` | sorted by provider |
| **7702** | year | int | when known |
| **7703** | stremioRef | `StremioRef { 1 type, 2 id }` | for Stremio items |
| **7704** | pinnedAt | int64 ms | when the entry is a favorite and pinned; see "Pinned titles and category sections" |

The "never" rule for 3/4/103/504/506 is about the **top level**. Inside `BackupAnime`, field 3 is
the title and must be written; 4, 504 and 506 are left out because we have no data for them.

`ExternalId.provider` values: `mal`, `anilist`, `kitsu`, `simkl`, `trakt`, `tmdb`, `imdb`, `tvdb`,
`anidb`. Values are strings (`"tt0944947"`, `"21"`).

Stremio items use the fixed source id `md5("stremio/all/1")` (computed like any Tachiyomi source id)
and keep `type/id` as their url (`series/tt0944947`); 7703 repeats that pair.

## `BackupEpisode` (Aniyomi)

| Field | Name | Type | Notes |
|---|---|---|---|
| 1 | url | string | always |
| 2 | name | string | always |
| 3 | scanlator | string | |
| 4 | seen | bool | |
| 5 | bookmark | bool | |
| 6 | lastSecondSeen | int64 | **milliseconds** |
| 7 | dateFetch | int64 ms | |
| 8 | dateUpload | int64 ms | |
| 9 | episodeNumber | float (fixed32) | |
| 10 | sourceOrder | int64 | |
| 11 | lastModifiedAt | int64 | pass-through only |
| 12 | version | int64 | pass-through only |
| 13 | memo | bytes | not written |
| 16 | totalSeconds | int64 | **milliseconds** |
| 501 | fillermark | bool | |
| 502 | summary | string | |
| 503 | previewUrl | string | |
| **7700** | season_number | double | when not -1 (unknown) |

### Position units

Despite the names, Aniyomi stores milliseconds in `lastSecondSeen` and `totalSeconds`. In
`ui/player/PlayerViewModel.kt` (aniyomiorg/aniyomi `main`, read 2026-11-29) the player computes
`val seconds = position * 1000L` and `val totalSeconds = duration * 1000L` from mpv's position
and duration in seconds, and assigns them to `last_second_seen` / `total_seconds`; the backup
mapper copies those columns unchanged. Our `position_ms` / `duration_ms` therefore map 1:1.

## `BackupAnimeHistory`, `BackupAnimeTracking`, `BackupCategory`, `BackupAnimeSource`

- **History:** 1 url, 2 lastRead (ms; last watched), 3 readDuration (ms watched in total).
- **Tracking:** 1 syncId (always), 2 libraryId (always, even 0: kotlinx declares it without a
  default), 3 mediaIdInt (read only, never written), 4 trackingUrl, 5 title, 6 lastEpisodeSeen
  (float), 7 totalEpisodes, 8 score (float), 9 status, 10 startedWatchingDate, 11
  finishedWatchingDate, 12 private, 100 mediaId (int64).
- **Category:** 1 name, 2 order, 3 id, 100 flags, **7700** section (string `anime` or `movies`; only on media
  categories at 502, only when the category belongs to one library; absent = shared by both).
- **Source:** 1 name, 2 sourceId.

### Tracker ids (`syncId`, `media_track.tracker_id`)

| Tracker | id | Origin |
|---|---|---|
| MyAnimeList | 1 | Aniyomi |
| AniList | 2 | Aniyomi |
| Kitsu | 3 | Aniyomi |
| Simkl | 101 | Aniyomi |
| Trakt | **7701** | ours (Aniyomi has no Trakt; taken from our 77xx range) |
| Hardcover | **7702** | ours (novels and books only; `novel_track.tracker_id`) |
| Novel Updates | **7710** | ours, Android, iOS and desktop (novels; website without an api, `novel_track.tracker_id`) |
| NovelList | **7711** | ours, Android, iOS and desktop (novels; `novel_track.tracker_id`; the novel's uuid is after `#` in the track url) |

Novel tracks (`BackupNovelTrack.syncId`, `novel_track.tracker_id`) use the same ids: MyAnimeList 1 and AniList 2 for
light and web novels, Hardcover 7702 for books.

## `ShioriExtras` (top-level 7700)

| Field | Name | Type |
|---|---|---|
| 1 | formatVersion | int, always written; currently 1 |
| 2 | appId | string: `shiori-ios`, `shiori-android` or `shiori-desktop` |
| 3 | stremioAddons | repeated `StremioAddon { 1 transportUrl, 2 manifestJson, 3 position, 4 enabled, 5 addedAt }` |
| 4 | mediaSourceRepos | repeated `MediaSourceRepo { 1 url, 2 name, 3 kind, 4 signingKey }` |
| 5 | settings | repeated `Setting { 1 key, then exactly one of: 2 bool, 3 sint64 (zigzag), 4 double, 5 string, 6 repeated string }` |
| 6 | novelRepos | repeated `NovelSourceRepo { 1 url, 2 name }`: LNReader plugin repos |
| 7 | mangaRepos | repeated `MangaSourceRepo { 1 url, 2 name, 3 kind }`: manga source repos that aren't APK repos |

- `StremioAddon.enabled` is always written, so a reader that defaults it to true or to false gets
  the same answer.
- `MediaSourceRepo.kind` is the string `shiori` (our signed `kind:"media"` index) or `zangetsu`.
- A `Setting` value field is always written, even when false, 0 or empty: its field number is the
  type. An empty string list can't be told apart from no value and reads as an empty list.
- `MangaSourceRepo.kind` is the repo's format. `url` is the address as the app stores it, `name` may be empty, and
  all three are always written. Kinds (format ids of `contracts/fixtures/sources/format-links.json`):

  | Kind | `url` | Runs on |
  | --- | --- | --- |
  | `yorin-js` | a Yorin JS `index.json` | all apps |
  | `aidoku` | an Aidoku source list | iOS, desktop, Android, Flutter (where Aidoku runs) |
  | `paperback` | a Paperback repository (the folder of its `versioning.json`) | all apps (sources step 3) |
  | `mana` | a Mana `sources.json` | all apps |
  | `suwatte` | a Suwatte `runners.json` | all apps |
  | `seanime` | a Seanime extension manifest (manga, online-streaming or torrent provider) | all apps |
  | `ireader` | an IReader repository, its Mihon-style `index.min.json` | all apps: JS entries through the IReader shim (step 3); APK and JAR entries through the JVM host (step 4, native Android and the Flutter app on Android) |
  | `kotatsu` | a Kotatsu parsers file (`.jar` or `.apk`) the user added; a file address, not a repository | native Android (step 4) |
  | `shosetsu` | a Shosetsu repository `index.json` | native Android, the Flutter app on Android (step 4) |

  - **IReader is one kind.** One IReader index lists JS bundles and APK/JAR extensions side by side (an entry may have
    `js`, `apk` and `jar`), so a repository is one row whatever the device runs from it: never two kinds for one
    address (`ireader-js`, `ireader-jvm` don't exist). A device with JS and JVM sides (Android) writes the address
    once and restores it into both.
  - **Every repo of these formats goes here**, whichever store the app keeps it in: Seanime manifests the app keeps
    with its media repos, IReader indexes it keeps with its novel repos (iOS and desktop `novel_source_repo.kind =
    'ireader'`, Flutter the same), Shosetsu and IReader repositories in the Flutter app's
    `manga.hostedSources.repositories` (which therefore never travels as a setting). They are not written to field 4
    (`mediaSourceRepos`) or field 6 (`novelRepos`, LNReader plugin repos only), and a restore puts each kind back in
    the store that app keeps it in.
  - A writer lists one address once: a repo kept in two stores (Android's IReader shim list and its JVM repository
    list) is written once, by the setup URL normalisation.
  - **Older layouts** (backups from the sources step 3 builds, before 2026-12-29) are still read
    (`contracts/fixtures/backup/repo_layout_cases.json`): a field 4 row of kind `paperback`, `mana`, `suwatte` or
    `seanime` (the Flutter app wrote its shim repos there) is read as a field 7 row of that kind, after the field 7 rows,
    and not restored as a media repo; a field 6 repo is restored as a novel repo as before, and when its fetched index
    is an IReader index (the `ireader` body rule of `sources/format-links.json`) the app keeps it as kind `ireader`, so
    its next backup writes it in field 7. Seanime manifests are field 7 on every app (iOS keeps them with its shim
    repositories, Android and desktop with their shim and manga repos, the Flutter app with its media repos).
  - APK repos never go here: Android keeps writing Mihon's in top-level 106 (Mihon and Aniyomi restore them from
    there) and Aniyomi's in `mediaSourceRepos` (kind `aniyomi`), so no APK reader is ever given a repo it can't
    install. Field 7 is new to stock Mihon and Aniyomi and to older Yorin builds, which skip it.
- Restoring `mangaRepos` merges into the device's repo lists: a repo whose URL, normalised as the setup keys
  (`setup-keys.json`), matches one the device has under any kind (kept ones included) is skipped, so the same address
  written two ways is one repo; the rest are added with the backup's URL (trimmed) under their kind; nothing is
  removed.
- **A kind the app doesn't run is kept** (since 2026-12-29; before, it was dropped): stored as it came (url, name,
  kind), never shown, fetched or run, and written back unchanged in the app's later backups, so a backup made on
  Android, restored on an iPhone and backed up there still carries its Kotatsu files and Shosetsu repositories. This
  holds for kinds the app knows but can't run (`kotatsu` and `shosetsu` on iOS, desktop and the Flutter app on the
  iPhone; `kotatsu` in the Flutter app, which doesn't keep parser addresses yet) and for kinds it doesn't know at
  all. Desktop runs `kotatsu` and `shosetsu` on its Yorin server's JVM host since step 4: the rows stay in its kept
  list (so they are written back as they came) and the server's repository store reads them.
  all. A build that learns to run a kept kind may move its rows into the real list. `contracts/fixtures/backup/
  manga_repos_cases.json` holds the cases every app runs (`added` and `kept`).
- Settings are app preferences. The app passes them in when it makes a backup and applies the ones it
  knows after a restore (`RestoreResult.settings`); they aren't stored in the database. Phones write media
  (watching) keys; desktop writes its own settings as `desktop.<key>` strings, each a JSON value
  (`apps/desktop/src/lib/settings/portable.json` lists which keys travel). Readers skip keys they don't know,
  so iOS and Android ignore `desktop.*` and desktop ignores the phones' keys.

## Novels (top-level 7701–7703)

Web novels, light novels and books (`docs/NOVELS_PLAN.md`, "Data, backup, sync"). Stock Mihon, J2K, Aniyomi and
builds without Novels skip these fields. They are additions, so `ShioriExtras.formatVersion` stays 1.

### `BackupNovel` (7701)

| Field | Name | Type | We write |
|---|---|---|---|
| 1 | source | int64 | always |
| 2 | url | string | always |
| 3 | title | string | when not empty |
| 4 | author | string | when known |
| 5 | artist | string | when known |
| 6 | description | string | when known |
| 7 | genres | repeated string | |
| 8 | status | int | the Tachiyomi status values (0 unknown, 1 ongoing, 2 completed, …) |
| 9 | coverUrl | string | when known; never a local file path |
| 10 | kind | int | 0 web novel, 1 light novel, 2 book; absent = 0 |
| 11 | dateAdded | int64 ms | |
| 12 | favorite | bool | always |
| 13 | categories | repeated int64 | novel category **order** values (like manga) |
| 14 | chapters | repeated `BackupNovelChapter` | see "Which chapters" |
| 15 | history | repeated `BackupNovelHistory` | |
| 16 | tracks | repeated `BackupNovelTrack` | |
| 17 | externalIds | repeated `ExternalId { 1 provider, 2 value }` | sorted by provider |
| 18 | viewerFlags | int | when not 0 |
| 19 | annotations | repeated `BackupNovelAnnotation` | every annotation of the novel, in insert order (2026-12-08) |
| **7700** | pinnedAt | int64 ms | when the novel is a favorite and pinned; see "Pinned titles and category sections" |

`ExternalId.provider` values for novels: `anilist`, `mal`, `hardcover`, `openlibrary`, `isbn` (strings, as
`BackupAnime.7701`).

Source ids and urls (`contracts/fixtures/novels/ids.json`): an LNReader plugin is `md5("lnreader|" + pluginId)` with
the plugin's `path` as url; local books are `md5("novel/local")` with url `sha256:<hex of the file>`; an OPDS server
is `md5("opds/" + serverURL + "/" + user)` with the entry's Atom `id`; Gutenberg is `md5("novel/gutenberg")` with
the ebook number. All are computed like any Tachiyomi source id (the Stremio rule).

### `BackupNovelChapter`

| Field | Name | Type | Notes |
|---|---|---|---|
| 1 | url | string | always; for a local book the spine item's zip path |
| 2 | name | string | always |
| 3 | number | float (fixed32) | -1 when unknown |
| 4 | volume | string | the volume name, when the source or the TOC has one |
| 5 | read | bool | |
| 6 | bookmark | bool | |
| 7 | locator | string | opaque, made by `shared/novel-reader`; written as stored |
| 8 | progress | double (fixed64) | 0…1 through the chapter |
| 9 | dateFetch | int64 ms | |
| 10 | dateUpload | int64 ms | |
| 11 | lastRead | int64 ms | when the locator was last set; decides which locator wins on restore |

### `BackupNovelAnnotation`

A bookmark with a location or a highlight, with its note (table `novel_annotation`, `docs/NOVELS_PLAN.md`,
"Annotations"). Golden cases: `contracts/fixtures/novels/annotations`.

| Field | Name | Type | Notes |
|---|---|---|---|
| 1 | chapterUrl | string | always; the `novel_chapter.url` it belongs to |
| 2 | locator | string | always; the shared reader's locator JSON, written as stored |
| 3 | kind | int | 0 bookmark, 1 highlight |
| 4 | color | int | 0–3, an index into the reader's palette |
| 5 | text | string | the quoted text, at most 1000 Unicode code points |
| 6 | note | string | |
| 7 | createdAt | int64 ms | |
| 8 | updatedAt | int64 ms | decides which side wins on restore |

Restore: entries with an unknown kind, a colour outside 0–3, an empty chapterUrl or locator are skipped. The rest
match on (chapterUrl, locator, kind); a new one is inserted, a match takes colour, text, note and updatedAt from the
side with the later updatedAt (a tie keeps the local row) and keeps the earlier non-zero createdAt. Builds without
annotations skip field 19.

### `BackupNovelHistory`, `BackupNovelTrack`, `BackupNovelSource`, novel categories

- **History:** 1 url (chapter url), 2 lastRead (ms), 3 readDuration (ms), as `BackupAnimeHistory`.
- **Track** (as `BackupAnimeTracking`, so the same code can write both): 1 syncId (tracker id, always), 2 libraryId
  (always, even 0), 3 reserved (never written: the anime message's `mediaIdInt` has no novel counterpart), 4
  trackingUrl, 5 title, 6 lastChapterRead (float), 7 totalChapters (int), 8 score (float), 9 status (int), 10
  startedReadingDate (int64 ms), 11 finishedReadingDate (int64 ms), 12 private (bool), 100 remoteId (int64).
- **Source (7703):** 1 name, 2 sourceId, as `BackupAnimeSource`.
- **Categories (7702):** the `BackupCategory` message (1 name, 2 order, 3 id, 100 flags), written with field 3 = the
  local id, as anime categories at 502.

### What never goes in

- Book files and their paths (`novel.file_path`). A restored local book shows "File missing: import it again";
  importing the file again matches it by its `sha256:` url and keeps its chapters, progress and categories.
- OPDS credentials. OPDS entries restore; the server has to be added again to browse it, and since the source id
  comes from its url and user, the same server and user match the restored entries.
- Downloaded chapter HTML.
- Novel repos in `ShioriExtras` field 4 (`MediaSourceRepo`): older builds would install them as media repos. They go
  in field 6, except IReader indexes, which go in field 7 as kind `ireader` (see `ShioriExtras`).

Settings travel as `novels.*` keys in `ShioriExtras` field 5; readers skip keys they don't know. They are the global
reader look, with the names and ranges of the shared reader's `settings` message (`shared/novel-reader/README.md`,
validated by its `normalizeSettings`; golden cases in `contracts/fixtures/novels/reader/settings-cases.json`).
Numbers clamp to the range and snap to the step (half up); an invalid value keeps the current one.

| Key | Type | Values (default) |
| --- | --- | --- |
| `novels.font` | string | `newsreader`, `atkinson`, `system-serif`, `system-sans`, `custom` (`newsreader`) |
| `novels.customFontName` | string | family name of the imported font, at most 100 characters (`""`); the font file is not in backups |
| `novels.fontSize` | sint64 | 12…40 px (18); older builds clamp to 14…28 |
| `novels.fontWeight` | sint64 | 300…700, steps of 100 (400) |
| `novels.lineSpacing` | double | 1.0…2.5, steps of 0.05 (1.6); older builds clamp to 1.3…2.0 |
| `novels.paragraphSpacing` | double | 0…2 em, steps of 0.1 (1) |
| `novels.paragraphIndent` | double | 0…3 em, steps of 0.1 (0) |
| `novels.letterSpacing` | double | −0.05…0.2 em, steps of 0.01 (0) |
| `novels.wordSpacing` | double | 0…0.5 em, steps of 0.01 (0) |
| `novels.align` | string | `auto`, `start`, `justify` (`auto`: justified for books, left for web novels) |
| `novels.justify` | bool | old key, still read and still written (`align == justify`) for older builds; `novels.align` wins |
| `novels.hyphenate` | bool | (true) |
| `novels.marginH` | sint64 | 0…160 px (32) |
| `novels.marginV` | sint64 | 0…120 px (24) |
| `novels.margin` | string | old key: `s`, `m`, `l` = `marginH` 16/32/56 and `marginV` 24; still read, and written as the preset nearest `marginH` for older builds; `marginH`/`marginV` win |
| `novels.maxWidth` | sint64 | line length in characters: 0 (none) or 40…120 (70) |
| `novels.columns` | string | `1`, `2`, `auto` (`1`); paged mode only |
| `novels.mode` | string | `paged`, `scroll` (`paged`) |
| `novels.pageTurn` | string | `none`, `slide`, `cover`, `fade`, `curl`, `scroll` (`slide`); the page-turn animation (`none` when motion is reduced; `curl` is a slide where 3D is missing; `scroll` turns vertically) |
| `novels.pageTurnSpeed` | string | `fast`, `normal`, `slow` (`normal`) |
| `novels.showHeader` | bool | the status header, in the page margin (paged) or as a quiet bar (scroll) (true) |
| `novels.showFooter` | bool | the status footer, likewise (true) |
| `novels.headerLeft`, `headerCentre`, `headerRight` | string | what a header slot shows: `none`, `chapterTitle`, `bookTitle`, `pageChapter`, `pageBook`, `percentBook`, `percentChapter`, `timeLeftChapter`, `timeLeftBook`, `clock`, `battery` (`chapterTitle`, `none`, `none`) |
| `novels.footerLeft`, `footerCentre`, `footerRight` | string | the same for the footer (`pageChapter`, `pageBook`, `timeLeftChapter`) |
| `novels.theme` | string | `paper`, `sepia`, `night`, `black`, `custom` (`paper`) |
| `novels.customBg` | string | `#RRGGBB` (`#FBF8F1`) |
| `novels.customFg` | string | `#RRGGBB` (`#1E1F55`); shown at 4.5:1 against `customBg` at least |
| `novels.customLink` | string | `#RRGGBB` (`#1E1F55`); same rule |
| `novels.dim` | sint64 | 0…60 % (0) |
| `novels.followSystem` | bool | (app's default; desktop and the reader's own default differ, see below) |
| `novels.dayTheme` | string | any theme (`paper`) |
| `novels.nightTheme` | string | any theme (`night`) |
| `novels.images` | string | `show`, `hide` (`show`) |
| `novels.publisherStyles` | string | `on`, `off` (`on`); EPUB only |
| `novels.chapterTitle` | bool | (true) |
| `novels.smartQuotes` | string | `auto`, `on`, `off` (`auto`): curly quotes, em dashes and ellipses; `auto` is on for books and off for web and light novels |
| `novels.dropCap` | string | `auto`, `on`, `off` (`auto`): drop cap and small-caps first line on a chapter's first paragraph; `auto` is on for books (EPUB, local files) and off for web and light novels |
| `novels.status` | string | `none`, `percent`, `page`, `timeLeft` (`percent`) |
| `novels.clock` | bool | (false) |
| `novels.battery` | bool | (false); iOS and Android |
| `novels.header` | bool | (true) |
| `novels.tapZones` | string | `edges`, `sides`, `bottom` (bottom half forward), `grid` (uses `tapGrid`), `off` (`edges`) |
| `novels.tapGrid` | string | nine cells row by row, comma separated, each `prev`, `next`, `menu`, `bookmark` or `none`; exactly nine known words or the value is ignored (`prev,menu,next,prev,menu,next,prev,menu,next`) |
| `novels.invertTaps` | bool | (false) |
| `novels.volumeKeys` | bool | (false); Android |
| `novels.keepAwake` | bool | (true); iOS and Android |
| `novels.autoScroll` | sint64 | 0 (off)…10 (0) |
| `novels.autoPageSeconds` | sint64 | 5…120 (30) |
| `novels.ttsRate` | double | 0.5…2.0, steps of 0.05 (1.0) |
| `novels.ttsVoice` | string | the platform's voice id, at most 200 characters (`""` = system default); a voice another platform does not have is ignored |
| `novels.profiles` | string | JSON `[{"name": string, "settings": {<the keys above, without the novels. prefix>}}]`: at most 5, names 1…40 characters and unique (case-insensitive) |

`followSystem`: the shared reader's own default is false (a host that sends only `theme` keeps working); each app
keeps its stored default (desktop: true). Not in backups: `lang`, `dir`, `reduceMotion`, `fontFaces`, `systemDark`
and the reading pace (`wpm`), which are per device or per chapter.

A restore applies the keys it finds on top of the current settings (a missing or invalid key keeps its value),
the old `novels.justify` and `novels.margin` first so that `novels.align`, `novels.marginH` and `novels.marginV` win.
Android writes and reads them as they are; desktop keeps the same group in its own `desktop.novels` value.

### Which chapters

Lean by default: only chapters with state are written (read, bookmarked, a locator or progress above 0, or a
history row). The `fullChapterLists` option (as `fullEpisodeLists`) writes every chapter. A web novel's next refresh
fills in the rest; a local book's list comes back from the file when it is imported again.

### Restore rules (novels)

- Entries match on (source, url). A new or never-refreshed entry takes the backup's details; favorite is OR-ed;
  date added, kind and viewer flags come from the backup.
- Novel categories match by name, case-insensitively, among novel categories only; missing ones are created at
  the end.
- Chapters match on url. `read` and `bookmark` are OR-ed. The locator and progress come together from the side with
  the later `lastRead` (on a tie the local ones stay). New chapters are inserted with the backup's fetch time (or
  now).
- History: the latest `lastRead` and the longest read time win.
- Tracks upsert per (novel, tracker).
- Annotations merge by (chapterUrl, locator, kind), the later `updatedAt` winning (see `BackupNovelAnnotation`).
- Novel repos are a union: a repo already added stays as it is.

## Binge queue (top-level 7704)

The Binge queue with the Reading plan's per-series daily counts (`contracts/fixtures/reading-plan/README.md`). One
`BackupQueueEntry` per queued series, in queue order:

| Field | Name | Type | Notes |
|---|---|---|---|
| 1 | source | int64 | always written |
| 2 | url | string | always written; the series' relative URL, as stored |
| 3 | dailyCount | int32 | chapters a day, 1–20; written only when set |

- Manga series only: the queue holds no anime and no novels.
- Restore is a union, like the other restore rules: the device's queue keeps its order, entries it lacks are
  appended in the backup's order, and a backup count fills in only where the device's series has none. Series not in
  the library still restore into the queue (it keys by source and URL). Counts are read through `dailyCount(raw)`
  (below 1 = none, above 20 = 20).
- Android also backs up the queue as the `binge_queue` and `binge_daily_counts` app preferences (Mihon's field 104,
  when app settings are included). When both are present, 7704 is merged after the preferences are restored.
- A backup without 7704 leaves the queue as it is. Older Yorin versions, stock Mihon, J2K and Aniyomi skip 7704.
- Never written: the reading lock's PIN, `unlockedUntil` and the PIN reset time (device-only).

## CloudStream repositories (top-level 7705)

Android only: the repositories of the CloudStream add-on (`docs/cloudstream-companion.md`) added in Yorin, with the
extensions installed from them. Written when "extension repos" is included in the backup; one entry per repository:

| Field | Name | Type | Notes |
|---|---|---|---|
| 1 | url | string | always written; the http(s) address of the repository file, as Yorin stores it |
| 2 | name | string | always written, may be empty |
| 3 | extensions | repeated `BackupCloudStreamExtension { 1 internalName (always written), 2 name }` | installed ones only |

- Not backed up: the `.cs3` files, the extensions' own settings (both live in the add-on) and the managed Stremio
  add-ons (`cloudstream-addon://<name>`), which are left out of `ShioriExtras.stremioAddons` and come back from the
  add-on.
- Restore is a union into Yorin's saved list (`contracts/fixtures/backup/cloudstream_cases.json`): a repository whose
  URL (trimmed) is already there keeps its place and name; the others are appended in backup order; URLs that aren't
  http(s) and empty internal names are skipped; the backup's extensions are marked installed (added when the list
  lacks them). Nothing is removed and nothing is fetched during the restore.
- The add-on's next reconcile (app in front, or the add-on installed) gives it the missing repositories and installs
  again every extension marked installed that it lists but hasn't installed, as after its data is wiped.
- iOS and desktop have no CloudStream: they read a backup with 7705 without error, skip it and never write it, as
  with 106. Older Yorin versions, stock Mihon, J2K and Aniyomi skip it too.

## Pinned titles and category sections

Added 2026-12-22 (`contracts/fixtures/library/README.md`). All four are additions that older builds, stock Mihon,
J2K and Aniyomi skip; `ShioriExtras.formatVersion` stays 1.

| Message | Field | Name | Type | Written |
| --- | --- | --- | --- | --- |
| `BackupManga` (top-level 1) | **7700** | pinnedAt | int64 ms | only for a favorite with `pinned_at > 0` |
| `BackupAnime` (501) | **7704** | pinnedAt | int64 ms | same |
| `BackupNovel` (7701) | **7700** | pinnedAt | int64 ms | same |
| `BackupCategory` at 502 | **7700** | section | string `anime` / `movies` | only for a media category with a section |

- An unpinned manga keeps its bytes, so a backup without pins is byte-identical to before; a pinned manga's message
  grows by the one field, which Mihon and J2K skip (they keep fields 1, 2 and 101 exactly as they were otherwise).
- Manga categories (2) and novel categories (7702) never carry 7700.
- Restore: `pinnedAt` is the later of the backup's and the device's (a restore never unpins); a media category
  matched by name keeps its own section unless it is shared, then it takes the backup's; a new one takes the
  backup's. Any value other than `anime` or `movies` reads as shared. Cases: `contracts/fixtures/library/cases.json`
  (`restorePinnedAt`, `restoreSection`); golden fixture `library_pins_small.tachibk` (below).

## Which episodes

By default only episodes with state are written: seen, bookmarked, filler, a position above 0, or a
history row. The `fullEpisodeLists` option writes every episode. Restoring a lean backup is fine: the
next refresh from the source fills the list in.

## Writing large backups

The format has no top-level length, so a backup can be written one top-level field at a time. iOS
(`AppDatabase.writeBackup(to:)`, batch 5) reads the library 100 titles a page (manga by id, then
media by id), encodes each entry as soon as it is read and feeds it to a streaming gzip that writes
to the file; only one page, the set of media ids (for the season-parent check) and a 64 KB
compression buffer are held. The bytes are exactly those of building the whole backup first
(`createBackup().encoded()`, kept as the reference): same field order, and zlib's output does not
depend on how its input is split. `BackupStreamWriterTests` checks this on a 1,280-title library at
several page sizes. Android reads the library in pages of 100 the same way (`docs/media-offline.md`
in the Android tree). Reading is unchanged: restore still decodes the whole file.

## Restore rules (both apps)

- Entries match on (source, url). A new or never-refreshed entry takes the backup's details;
  favorite is OR-ed; date added, flags, update strategy, fetch type and season number come from the
  backup.
- Categories match by name, case-insensitively; missing ones are created at the end.
- Episodes match on url. `seen`, `bookmark` and `filler` are OR-ed. The higher position wins unless
  the episode is (now) seen; the longer duration wins. New episodes are inserted with the backup's
  fetch time (or now).
- History: the latest `last_seen` and the longest watch time win.
- Tracks upsert per (entry, tracker).
- Seasons: 502/503 ids from the writing app are mapped to local ids after all entries are in.
- Stremio add-ons and media repos are a union: an add-on or repo already installed stays as it is.
- Manga repos (`ShioriExtras` 7) are a union by normalised URL; see "`ShioriExtras`".
- Aniyomi backups (current or old layout) restore into the same tables; with no 7700 their entries
  are anime.
- Pins and media category sections: see "Pinned titles and category sections".

## Translation settings (`ShioriExtras` field 5)

The translation engine's settings (`docs/translation-engine.md`) travel as `translation.*` keys in `ShioriExtras`
field 5, written and read by all four apps (desktop too, not as `desktop.*`). No new field number; the keys are
additions, so `formatVersion` stays 1 and older builds skip them. The list, types, defaults and the restore rules
(`normalizeSetting`: unknown keys skipped, wrong types and invalid values keep the current one, numbers clamp) are in
`contracts/fixtures/translation/backup-keys.json` and its README, "Backup".

| Key | Type | Values (default) |
| --- | --- | --- |
| `translation.mode` | string | `online`, `device`, `key` (`online`) |
| `translation.source` | string | `auto` or a `languages.json` code (`auto`) |
| `translation.target` | string | `""` = the app language, or a code (`""`) |
| `translation.provider` | string | a `providers.json` id with mode `key` (`openai`) |
| `translation.model` | string | at most 200 characters; `""` = the provider's default (`""`) |
| `translation.baseUrl` | string | `""` or an http(s) URL (`""`); only providers with an editable base URL use it |
| `translation.deviceModel` | string | on-device model id; `""` = the system engine (`""`) |
| `translation.subtitles.selectWhenReady` | bool | (true) |
| `translation.subtitles.saveWithDownloads` | bool | (true) |
| `translation.books.show` | string | `translated`, `original`, `both` (`translated`) |
| `translation.books.ahead` | sint64 | 1…10 paragraphs (3) |
| `translation.manga.ocr` | string | `fast`, `accurate` (`accurate`) |
| `translation.manga.minConfidence` | double | 0…1, steps of 0.05 (0.5) |
| `translation.manga.font` | string | lettering font id, at most 100 characters (`""`) |
| `translation.manga.textCase` | string | `auto`, `upper`, `normal` (`auto`) |
| `translation.manga.ahead` | sint64 | 0…5 pages (2) |
| `translation.manga.showOriginal` | bool | (false) |

Never written: API keys and tokens, the translation cache, downloaded on-device models and language packs, and
translated subtitle files.

## Golden fixtures

`contracts/fixtures/backup/` holds synthetic backups made by iOS (`MediaFixtureExportTests`, rerun
with `WRITE_MEDIA_FIXTURES=1 swift test --package-path Packages/MangaKit --filter MediaFixtureExport`):

- `media_compat_small.tachibk`: one manga plus two anime (one a season of the other), a TV show and
  a Stremio movie, two anime categories, three sources and every kind of extra and setting.
- `media_compat_large.tachibk`: 40 manga and 400 media entries with 24 episodes each.
- `media_compat_expected.json`: per fixture, the sha256 of the **uncompressed** protobuf (gzip
  bytes vary between zlib builds), the sha256 of fields 1/2/101 re-encoded on their own
  (`mangaOnlySha256`, what stock Mihon sees), counts and totals, the top-level field numbers, and for
  the small fixture every entry in full. Int64 ids are strings, since source ids exceed 2^53.

`manga_repos_small.tachibk` (made by `MangaRepoBackupTests`, same flag): one manga and `ShioriExtras` with
`mangaRepos` only (a `yorin-js` repo, an Aidoku list and a kind no app knows). `manga_repos_expected.json` pins its
protobuf and `mangaOnlySha256` and lists the repos; `manga_repos_cases.json` (written by hand) holds the restore
merge cases (what is added to the run lists, what is kept unrun), with the step 3 and step 4 kinds. Every app decodes the fixture, writes the same field 7 bytes back and runs the cases.

`cloudstream_small.tachibk` (made by Android's `CloudStreamBackupTest`; delete it to regenerate): the manga records
of `manga_repos_small` followed by 7705 (two repositories, one with two extensions, one with none).
`cloudstream_expected.json` pins its protobuf, `mangaOnlySha256` (the same as `manga_repos_small`'s) and the
repositories; `cloudstream_cases.json` (by hand) holds the restore merge cases, run by Android. iOS and desktop
decode the fixture, find the same manga and write back fields 1/2/101 only.

`library_pins_small.tachibk` (made by iOS `LibraryPinsBackupTests`, same flag): a pinned and an unpinned manga, a
pinned anime and an unpinned movie, media categories with sections `anime`, `movies` and none, a pinned novel and a
novel category. `library_pins_expected.json` pins its protobuf and lists each entry's `pinnedAt` and each category's
`section`. Every app decodes it, checks those values and writes the same bytes for the new fields.

Android should decode both with stock Mihon's `Backup.serializer()` (manga equal to the iOS
summary) and with Aniyomi's models (anime, episodes, positions, categories and tracks equal), and
the reverse with fixtures it makes.

Planned for Novels: `novels_small.tachibk` and `novels_expected.json` (a manga, a web novel, a light novel with
volumes, a local book with no file, novel categories, tracks including Hardcover, and `novelRepos`), made by the
first platform that writes 7701–7703. Stock Mihon must still restore its manga from it, and its `mangaOnlySha256`
must match.
