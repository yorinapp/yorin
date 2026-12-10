# Folder sync ("Shiori Sync" folder) fixtures

Files as the iOS app writes them into `<picked folder>/Shiori Sync/`. The format is `MangaSync` format 3
(`apps/ios/Packages/MangaKit/Sources/MangaData/Sync/SyncModels.swift`, `SyncCoding.swift`) for
`devices/<installID>.json` and media format 1 (`docs/media-sync.md`) for `media/<installID>.json.gz` (stored here
uncompressed). Every app with folder sync (iOS, desktop `crates/yorin-sync`, Android `feature-sync`) must decode
them, re-encode them byte for byte, and merge them with the shared rules.

| File | What it checks |
| --- | --- |
| `ios-devices-format3.json` | a current manga device file: decode, re-encode identically, merge into a fresh device |
| `ios-devices-format1.json` | an old format-1 file is still read |
| `ios-devices-newer.json` | `minReader` newer than the app: the file is skipped and reported, never an error for the sync |
| `ios-media.json` | a media file (gunzipped): decode, re-encode identically, merge |
