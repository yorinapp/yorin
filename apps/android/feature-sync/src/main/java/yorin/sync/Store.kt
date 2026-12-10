package yorin.sync

/** What applying other devices' manga changes did here (`SyncApplyReport`). */
data class SyncApplyReport(
    /** Manga in another device's library that were not on this one. */
    val mangaAdded: Int = 0,
    /** Library membership, categories, reader settings and edited details. */
    val mangaChanged: Int = 0,
    val chaptersChanged: Int = 0,
    val categoriesChanged: Int = 0,
    val tracksChanged: Int = 0,
) {
    val total: Int get() = mangaAdded + mangaChanged + chaptersChanged + categoriesChanged + tracksChanged
}

/** What applying other devices' media changes did here (`MediaSyncApplyReport`). */
data class MediaSyncApplyReport(
    val mediaAdded: Int = 0,
    val mediaChanged: Int = 0,
    val episodesChanged: Int = 0,
    val categoriesChanged: Int = 0,
    val tracksChanged: Int = 0,
) {
    val total: Int get() = mediaAdded + mediaChanged + episodesChanged + categoriesChanged + tracksChanged
}

/** What applying other devices' novel changes did here (`NovelSyncApplyReport`). */
data class NovelSyncApplyReport(
    /** Novels in another device's library that were not on this one. */
    val novelsAdded: Int = 0,
    /** Library membership, categories and flags. */
    val novelsChanged: Int = 0,
    val chaptersChanged: Int = 0,
    val categoriesChanged: Int = 0,
    val tracksChanged: Int = 0,
) {
    val total: Int get() = novelsAdded + novelsChanged + chaptersChanged + categoriesChanged + tracksChanged
}

data class MangaApplyResult(val report: SyncApplyReport, val snapshot: SyncSnapshot)

data class MediaApplyResult(val report: MediaSyncApplyReport, val snapshot: MediaSyncSnapshot)

data class NovelApplyResult(val report: NovelSyncApplyReport, val snapshot: NovelSyncSnapshot)

/**
 * This device's database, as sync sees it (the app implements it over SQLDelight; desktop's `manga_db.rs` and
 * `media_db.rs` are the reference). Values carry the times the change-tracking recorded, so a change taken from
 * another device keeps that device's time.
 */
interface SyncLocalStore {
    /** This device's manga state as it would be published (`manga_snapshot`). [device] labels the reading positions set here. */
    suspend fun mangaSnapshot(device: SyncPositionDevice?): SyncSnapshot

    /**
     * `apply_manga`, in one transaction: read the local state, `SyncMerge.merge(listOf(local) + remotes)`, write
     * the merged state with change tracking suppressed (so the other devices' times are kept), and return what
     * changed plus the local state read back, which is what this device publishes. Applying the same snapshots
     * again changes nothing.
     */
    suspend fun applyManga(remotes: List<SyncSnapshot>, device: SyncPositionDevice?): MangaApplyResult

    /** `media_snapshot`. */
    suspend fun mediaSnapshot(device: SyncPositionDevice?): MediaSyncSnapshot

    /** `apply_media`: the same for watching, with `SyncMerge.mergeMedia`. */
    suspend fun applyMedia(remotes: List<MediaSyncSnapshot>, device: SyncPositionDevice?): MediaApplyResult

    /** `novel_snapshot`. */
    suspend fun novelSnapshot(device: SyncPositionDevice?): NovelSyncSnapshot

    /** `apply_novels`: the same for novels, with `SyncMerge.mergeNovels`. */
    suspend fun applyNovels(remotes: List<NovelSyncSnapshot>, device: SyncPositionDevice?): NovelApplyResult
}
