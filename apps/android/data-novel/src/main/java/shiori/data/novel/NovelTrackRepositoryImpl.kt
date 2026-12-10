package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.repository.NovelTrackRepository

@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelTrackRepositoryImpl(
    private val database: NovelDatabase,
) : NovelTrackRepository {

    override suspend fun getByNovelId(novelId: Long): List<NovelTrack> =
        database.novel_trackQueries.getByNovelId(novelId).awaitAsList().map { it.toDomain() }

    override suspend fun upsert(track: NovelTrack) {
        database.novel_trackQueries.insert(
            novelId = track.novelId,
            trackerId = track.trackerId,
            remoteId = track.remoteId,
            libraryId = track.libraryId,
            title = track.title,
            lastChapterRead = track.lastChapterRead,
            totalChapters = track.totalChapters,
            status = track.status,
            score = track.score,
            remoteUrl = track.remoteUrl,
            startDate = track.startDate,
            finishDate = track.finishDate,
            private = track.private,
        )
    }

    override suspend fun delete(novelId: Long, trackerId: Long) {
        database.novel_trackQueries.delete(novelId, trackerId)
    }
}
