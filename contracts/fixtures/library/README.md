# Library contract: pinned titles and media category sections

Two pieces of library state every app stores, backs up and syncs the same way (approved 2026-12-22):

1. **Pinned titles.** Any library title (manga, anime, movies and TV, novels and books) can be pinned to the top.
2. **Media category sections.** A media category (anime, movies and TV share one category list) belongs to the
   Anime library, the Movies & TV library, or both.

`cases.json` holds the cases every app runs (iOS `LibraryPinsFixtureTests` in `MangaCoreTests` and
`MangaDataTests`, Android `LibraryPinsFixtureTest` in `domain` and `LibraryFieldsFixtureTest` in
`feature-account`, desktop `yorin-db` `tests/library_pins.rs`, `yorin-account` `library_fields` and
`src/lib/library/pins.test.ts`). Times are milliseconds since the epoch.

## Pinned titles

- Stored per title as `pinned_at`: when it was pinned, in ms; **0 = not pinned** (negative values read as 0).
- Only library titles (favorite) are pinned. Removing a title from the library clears its pin, on every write path
  (a database trigger on every app). Adding it back does not restore the pin. iOS and desktop keep the time in a
  `pinned_at` column; Android keeps it in side tables (`manga_pin`, `media_pin`, `novel_pin`; no row = 0), so its
  Mihon-shaped tables stay as they are.
- Pinning sets `pinned_at` to now (the sync clock: device time plus the server offset when signed in); unpinning
  sets it to 0. Pinning a title that is already pinned moves it to the top (a new time).

### `pinnedFirst(items in the active order) -> items`

Cases: `pinnedFirst`, `{name, items: [{id, pinnedAt}], expect: [id]}`. `items` is already in the order the library's
active sort and filters produced (any sort mode, ascending or descending).

1. Pinned titles (`pinnedAt > 0`) come first, **most recently pinned first** (`pinnedAt` descending).
2. Pinned titles with the same `pinnedAt` keep their order from the active sort.
3. Unpinned titles follow, in the active order, unchanged.

So the pinned group is the same whatever the sort mode or direction; changing the sort only reorders the rest. The
rule applies in every library tab and category (a title pinned in one category is pinned in every category it is
in) and after search and filters (a filtered-out pinned title is not shown). Lists that aren't the library
(Updates, History, Browse) ignore pins.

## Media category sections

- Stored per media category as `section`: `anime`, `movies` (Movies & TV) or none (**shared**: shown in both).
- Manga and novel categories have no section.

### `section(raw) -> anime | movies | null`

Cases: `section`, pairs `[raw, expect]`. Exactly `anime` or `movies` (case-sensitive, untrimmed) keeps its value;
anything else (null, empty, other strings, from a newer build or bad data) is shared (`null`).

### `categoriesIn(categories, section) -> categories`

Cases: `categoriesIn`, `{name, categories: [{name, section}], expect: {anime: [name], movies: [name]}}`. A library
shows the categories whose `section(raw)` is its own or null, in their stored order. Each app's category editor for
a library lists the same set; creating a category there gives it that library's section.

Category names stay unique across all media categories (cloud sync keys categories by kind and name, and media
categories share kind `anime`), so "Favourites" can't exist once per section.

## Backups (`docs/media-backup-format.md`)

| Message | Field | Name | Type | Written |
| --- | --- | --- | --- | --- |
| `BackupManga` | 7700 | pinnedAt | int64 ms | only when the manga is a favorite and pinned (> 0) |
| `BackupAnime` | 7704 | pinnedAt | int64 ms | same |
| `BackupNovel` | 7700 | pinnedAt | int64 ms | same |
| `BackupCategory` | 7700 | section | string `anime` / `movies` | only on media categories (top-level 502) with a section |

Not written when absent, so an unpinned library's bytes are unchanged and stock Mihon, J2K and Aniyomi skip them.
Manga (field 2) and novel (7702) categories never carry 7700.

Restore:

- `restorePinnedAt`: `{local (null = new title), backup, expect}`. The later of the two pins wins
  (`max(local, backup)`, negatives as 0), so a restore never unpins and never moves a newer pin back.
- `restoreSection`: `{local, isNew, backup, expect}`. Categories still match by name (case-insensitive); a new
  category takes the backup's `section(raw)`; an existing shared one takes it too; an existing one with a section
  keeps its own.

`backup/library_pins_small.tachibk` (made by iOS `LibraryPinsBackupTests`, rerun with `WRITE_MEDIA_FIXTURES=1`) holds a
pinned and an unpinned manga, a pinned anime and an unpinned movie, three media categories (anime, movies, shared),
a pinned novel and a novel category. `backup/library_pins_expected.json` pins its protobuf and lists every
`pinnedAt` and `section`; each app decodes it and checks them, and checks that it writes the same field bytes.

## Sync (`contracts/fixtures/sync/README.md`)

- **Library rows** carry `pinned_at` (number, ms; 0 = not pinned). New builds always write it (`rowFields`); a title
  out of the library writes 0. A pin or unpin is a change of the row (its change stamp is part of the row's
  `updated_at`), so it travels like favorite and categories: last write wins per row.
- Applying a library row that wins (`syncPinnedAt`, `{local (null = new), favorite, data, expect}`): the field
  present → its value (not a number or negative → 0); absent (a build that doesn't know pins) → the local pin
  stays; a row with `favorite: false` always leaves the title unpinned.
- **Category rows** of kind `anime` carry `section`: `anime`, `movies` or `""` (shared). New builds always write it;
  manga and novel category rows never do. Changing a category's section is a change of the row.
- Applying a category row that wins (`syncSection`, `{local, data, expect}`): present → `section(raw)` (`""`, null
  and unknown values are shared); absent → the local section stays.
- Older builds keep unknown fields of the server's copy and send them back unchanged, so they don't drop either
  field when they push a row.
