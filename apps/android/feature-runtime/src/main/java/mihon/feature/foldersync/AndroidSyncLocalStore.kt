package mihon.feature.foldersync

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import shiori.data.media.MediaSyncDatabase
import shiori.data.novel.NovelSyncDatabase
import tachiyomi.data.sync.MangaSyncDatabase
import yorin.sync.MangaApplyResult
import yorin.sync.MediaApplyResult
import yorin.sync.MediaSyncSnapshot
import yorin.sync.NovelApplyResult
import yorin.sync.NovelSyncSnapshot
import yorin.sync.PositionRow
import yorin.sync.SyncLocalStore
import yorin.sync.SyncPositionDevice
import yorin.sync.SyncSnapshot

/** This device's manga, media and novel databases as folder sync sees them. */
@Inject
@SingleIn(AppScope::class)
class AndroidSyncLocalStore(
    private val manga: MangaSyncDatabase,
    private val media: MediaSyncDatabase,
    private val novels: NovelSyncDatabase,
) : SyncLocalStore {

    override suspend fun mangaSnapshot(device: SyncPositionDevice?): SyncSnapshot = manga.snapshot(device)

    override suspend fun applyManga(remotes: List<SyncSnapshot>, device: SyncPositionDevice?): MangaApplyResult =
        manga.apply(remotes, device)

    override suspend fun mediaSnapshot(device: SyncPositionDevice?): MediaSyncSnapshot = media.snapshot(device)

    override suspend fun applyMedia(remotes: List<MediaSyncSnapshot>, device: SyncPositionDevice?): MediaApplyResult =
        media.apply(remotes, device)

    override suspend fun novelSnapshot(device: SyncPositionDevice?): NovelSyncSnapshot = novels.snapshot(device)

    override suspend fun applyNovels(remotes: List<NovelSyncSnapshot>, device: SyncPositionDevice?): NovelApplyResult =
        novels.apply(remotes, device)

    /** Differs between two reads when anything was tracked as changed in between (a sync's own writes included). */
    suspend fun changeMarker(): String =
        manga.changeMarker() + "|" + media.changeMarker() + "|" + novels.changeMarker()

    /** For the detail page's "Continue from page 23 · iPhone"; feed it to `mangaPositionHint`. */
    suspend fun mangaPositionRow(mangaId: Long): PositionRow? = manga.positionRow(mangaId)

    /** For "Continue at 12:31 · iPad"; feed it to `mediaPositionHint`. */
    suspend fun mediaPositionRow(mediaId: Long): PositionRow? = media.positionRow(mediaId)

    /** For "Continue on iPad · Ch. 48"; feed it to `novelPositionHint`. */
    suspend fun novelPositionRow(novelId: Long): PositionRow? = novels.positionRow(novelId)
}
