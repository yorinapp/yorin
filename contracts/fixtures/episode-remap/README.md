# episode-remap

Which stored episode row each episode of the new source takes over when a title moves to another source ("Watching
from", `docs/anilist-search.md`), so the episode being watched keeps its real episode. `cases.json` holds the rule
(`about`) and the cases; every platform runs all of them:

- Desktop: `crates/yorin-db/src/media.rs` `remap_episodes`, test `crates/yorin-db/tests/episode_remap.rs`
- iOS: `MangaData/Media/AppDatabase+MediaMove.swift` `MediaEpisodeRemap.plan`, test `MangaDataTests/Media/MediaMoveTests.swift`
- Android: `mihon/feature/media/ui/detail/MediaSync.kt` `MediaSync.remap`, test `MediaSyncTest.kt`

The url-level cases (duplicate urls, urls the rows trade) are in `cloudstream-anime/cases.json` "moves".
