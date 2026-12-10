# Novel annotations

Bookmarks with a location, highlights and notes (`docs/NOVELS_PLAN.md`, "Annotations"): the `novel_annotation`
table (iOS migration `v112-novel-annotations`, exported to the desktop; Android `novel.db` version 2) and
`BackupNovel` field 19 (`docs/media-backup-format.md`, "Novels"). Not in account sync yet.

## Table

`novel_annotation`: `_id`, `novel_id` (cascade on delete), `chapter_url`, `locator` (the shared reader's locator
JSON), `kind` (0 bookmark, 1 highlight), `color` (0–3, an index into the reader's palette), `text` (the quoted text,
at most 1000 Unicode code points), `note`, `created_at`, `updated_at` (ms). Unique on
(`novel_id`, `chapter_url`, `locator`, `kind`).

Saving through an app's repository stamps `updated_at` (and `created_at` when new), clamps the colour to 0–3 and cuts
the text to 1000 code points. A save without an id upserts on the unique key.

## `backup-cases.json`: round trip

`BackupNovelAnnotation`: 1 chapterUrl (always), 2 locator (always), 3 kind, 4 color, 5 text, 6 note, 7 createdAt,
8 updatedAt (each written when not 0 or empty). A backup writes a novel's annotations in insert order.

- `annotations[]`: encoding `annotation` must give exactly `hex`; decoding `hex` must give `annotation`. The third
  case has an unknown kind and colour: decoding keeps them, only restore skips them.
- `novel`: a whole `BackupNovel` (source, url, title, favorite true, annotations); same two checks, which pin field 19.

## `merge-cases.json`: restore

For each case: one novel; insert `local` as stored rows (with their times); restore `backup` into that novel; the
novel's rows sorted by (`chapterUrl`, `locator`, `kind`) must equal `expected`, and the restore must report `added`
new rows. The rules:

1. Skip entries with an unknown kind (not 0 or 1), a colour outside 0–3, an empty chapter url or an empty locator.
2. Match on (`chapterUrl`, `locator`, `kind`). No match: insert as is (text cut to 1000 code points).
3. A match: the side with the later `updatedAt` wins `color`, `text`, `note` and `updatedAt`; a tie keeps the local
   row. `createdAt` becomes the earlier of the two, a 0 counting as unknown.
4. Entries apply in order, so a repeated key in one backup merges with the row the earlier entry left.

## Readers

| Fixture | iOS (`MangaKit`) | Android | Desktop |
| --- | --- | --- | --- |
| `backup-cases.json` | `NovelAnnotationTests` (`MangaDataTests`) | `NovelAnnotationBackupTest` (`app`) | `annotation_backup_cases` in `crates/yorin-backup/src/novel_model.rs`; `annotations_round_trip_through_a_backup` in `crates/yorin-backup/tests/novels.rs` |
| `merge-cases.json` | `NovelAnnotationTests` (`MangaDataTests`) | `NovelAnnotationRepositoryTest` (`data-novel`) | `annotation_merge_cases` in `crates/yorin-backup/tests/novels.rs` |
