# Android folder sync ("Shiori Sync" folder)

Closes the PARITY gap "Folder sync" and "Continue on another device" on Android (DESKTOP_PLAN §2.7 follow-up).
Android reads and writes the same `Shiori Sync` folder as iOS and desktop, so a Windows + Android user (Syncthing,
Dropbox, OneDrive, a USB/NAS share) syncs with no account. Account sync (`feature-account`) stays as it is; the two
are independent and may both be on.

## Reference code

| Part | iOS (reference) | Desktop port |
| --- | --- | --- |
| Manga file, format 3 | `MangaKit/Sources/MangaData/Sync/Sync{Models,Coding,Merge,Position,Extras}.swift` | `crates/yorin-sync/src/{model,json,merge,position}.rs` |
| Media file, format 1 | `MangaData/Sync/MediaSync{Models,Merge}.swift`, `docs/media-sync.md` | `media_model.rs` |
| Novels file, format 1 | `MangaData/Sync/NovelSync*.swift`, `MangaSync/NovelSyncFile.swift`, `docs/media-sync.md` ("Novels") | `novel_model.rs`, `novel_db.rs`, `merge_novels` |
| Folder, files, engine | `MangaKit/Sources/MangaSync/*.swift` | `folder.rs`, `file.rs`, `engine.rs` |
| Change tracking (triggers) | `MangaData/Sync/SyncSchema.swift`, `MediaSyncSchema.swift` | `stamps.rs` |
| Snapshot / apply to the DB | `SyncLocalState.swift`, `SyncApply.swift`, `MediaSync{LocalState,Apply}.swift` | `manga_db.rs`, `media_db.rs` |
| Settings, schedule, hint | `App/Sync/{SyncSettingsView,SyncSchedule,SyncLifecycle,ReadingPositionSync,WatchPositionSync}.swift` | `src-tauri/src/sync.rs`, `sync_hint` |

## Decisions

1. **Byte-compatible files.** Android writes `devices/<installID>.json` (format 3) and `media/<installID>.json.gz`
   (media format 1) exactly as iOS does: same keys, sorting, omitted defaults, heartbeat (6 h), `minReader` honoured,
   newer/unreadable files skipped and reported. Shared fixtures: `contracts/fixtures/folder-sync`.
2. **Change tracking by triggers, as on iOS.** The iOS manga schema is Mihon's, so `SyncSchema.swift`'s triggers port
   almost as written: a `data` migration adds `sync_changes`, `sync_flags` (suppress, clock), `sync_position_devices`,
   `categories.sync_uuid` and the triggers; a `data-media` migration adds the `media_sync_*` equivalents. Every
   write path is covered and sync writes keep the other devices' times (suppress on while applying).
3. **Module split.** New pure-Kotlin/JVM-testable module `:feature-sync` (package `yorin.sync`): models, codec,
   merge, positions, folder engine over a small `SyncDir` interface (a `java.io.File` impl for tests). The app
   implements the DB side (snapshot/apply over SQLDelight) and a SAF `SyncDir` (`DocumentFile` over a persisted
   `ACTION_OPEN_DOCUMENT_TREE` grant).
4. **Extras.** Android publishes no iOS app settings and no covers (like desktop); it keeps and re-reads other
   devices' `x` untouched. Its own settings are not synced.
5. **When.** On app start, on returning to the foreground, 10 s after a local change (debounced), and Sync now.
   No background work. Placeholder files (`.<name>.icloud`) are skipped and counted as pending.
6. **UI.** Settings › Backup and sync › Folder sync: pick folder, on/off, Sync now, last sync, devices seen
   (forget device), skipped files with the reason. Detail pages show "Continue at 12:31 · iPad" / "Continue
   reading p. 14 · iPad" when the latest position came from another device (the desktop `sync_hint` behaviour).
   Plain and Friends flavours both get it (not a social feature).

## Phases

1. `:feature-sync` core with fixture and merge tests (ported from desktop `tests/manga.rs`, `tests/media.rs` and
   iOS `MangaSyncTests`).
2. App side: migrations, snapshot/apply, SAF folder, scheduling, settings screen, detail hint, strings.

## Novels

`novels/<installID>.json.gz` joins the folder (`NovelModel.kt`, `NovelSyncFile`, `SyncMerge.mergeNovels` in
`:feature-sync`; the database side is `NovelSyncDatabase` in `:data-novel`, over the triggers already in `novel.db`).
`runFolderSync(..., novels = true)` reads and writes it only while Novels is enabled on the device
(`MediaPreferences.novelsEnabled`); with it off `novels/` is never listed, read, written or reported. The novel detail
page shows "Continue on iPad · Ch. 48" from the locator's device, as the manga and media pages do. No shared novels
fixture exists in `contracts/fixtures/folder-sync` yet: the tests re-encode the file documented in
`docs/media-sync.md` and port desktop's `tests/novels.rs`.
