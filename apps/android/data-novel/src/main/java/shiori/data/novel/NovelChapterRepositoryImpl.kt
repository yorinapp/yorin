package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOneOrNull
import app.cash.sqldelight.coroutines.asFlow
import app.cash.sqldelight.coroutines.mapToList
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelHistory
import shiori.domain.novel.model.NovelProgress
import shiori.domain.novel.model.NovelRecent
import shiori.domain.novel.repository.NovelChapterRepository

@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelChapterRepositoryImpl(
    private val database: NovelDatabase,
) : NovelChapterRepository {

    override suspend fun getById(id: Long): NovelChapter? =
        database.novel_chapterQueries.getById(id).awaitAsOneOrNull()?.toDomain()

    override suspend fun getByNovelId(novelId: Long): List<NovelChapter> =
        database.novel_chapterQueries.getByNovelId(novelId).awaitAsList().map { it.toDomain() }

    override fun getByNovelIdAsFlow(novelId: Long): Flow<List<NovelChapter>> =
        database.novel_chapterQueries.getByNovelId(novelId).asFlow().mapToList(Dispatchers.IO)
            .map { rows -> rows.map { it.toDomain() } }

    override suspend fun sync(list: List<NovelChapter>, novelId: Long, now: Long): Int =
        database.transactionWithResult {
            val queries = database.novel_chapterQueries
            val stored = queries.getByNovelId(novelId).awaitAsList().map { it.toDomain() }
            val dropped = stored.associateByTo(LinkedHashMap()) { it.url }
            val firstSync = stored.isEmpty()
            var added = 0
            list.forEachIndexed { order, incoming ->
                val known = dropped.remove(incoming.url)
                if (known != null) {
                    queries.updateFromSource(
                        name = incoming.name,
                        number = incoming.number,
                        volume = incoming.volume,
                        sourceOrder = order.toLong(),
                        dateUpload = incoming.dateUpload,
                        id = known.id,
                    )
                } else {
                    queries.insert(
                        novelId = novelId,
                        url = incoming.url,
                        name = incoming.name,
                        number = incoming.number,
                        volume = incoming.volume,
                        sourceOrder = order.toLong(),
                        dateUpload = incoming.dateUpload,
                        dateFetch = if (firstSync) 0 else now,
                        read = incoming.read,
                        bookmark = incoming.bookmark,
                        locator = incoming.locator,
                        progress = incoming.progress,
                        lastRead = incoming.lastRead,
                        downloaded = incoming.downloaded,
                    )
                    if (!firstSync) added++
                }
            }
            val withHistory = database.novel_historyQueries.chapterIdsWithHistory(novelId).awaitAsList().toSet()
            val removable = dropped.values.filter { !it.hasState && it.id !in withHistory }.map { it.id }
            if (removable.isNotEmpty()) queries.deleteByIds(removable)
            added
        }

    override suspend fun setRead(ids: List<Long>, read: Boolean) {
        if (ids.isEmpty()) return
        if (read) database.novel_chapterQueries.setRead(true, ids) else database.novel_chapterQueries.setUnread(ids)
    }

    override suspend fun setBookmark(ids: List<Long>, bookmark: Boolean) {
        if (ids.isEmpty()) return
        database.novel_chapterQueries.setBookmark(bookmark, ids)
    }

    override suspend fun saveProgress(chapterId: Long, progress: NovelProgress, time: Long) {
        database.transaction {
            database.novel_chapterQueries.setProgress(
                locator = progress.locator,
                progress = progress.progress.coerceIn(0.0, 1.0),
                markRead = progress.markRead,
                time = time,
                id = chapterId,
            )
            database.novel_historyQueries.upsert(chapterId, time, progress.readMs.coerceAtLeast(0))
        }
    }

    override suspend fun setDownloaded(ids: List<Long>, downloaded: Boolean) {
        database.transaction { ids.forEach { database.novel_chapterQueries.setDownloaded(downloaded, it) } }
    }

    override fun getRecentAsFlow(limit: Long): Flow<List<NovelRecent>> =
        database.novel_historyQueries.getRecent(limit).asFlow().mapToList(Dispatchers.IO).map { rows ->
            rows.map { NovelRecent(it.novel_id, it.chapter_id, it.last_read, it.read_duration_ms) }
        }

    override suspend fun getHistory(novelId: Long): List<NovelHistory> =
        database.novel_historyQueries.getByNovelId(novelId).awaitAsList().map { it.toDomain() }

    override suspend fun removeHistory(novelId: Long) {
        database.novel_historyQueries.deleteByNovelId(novelId)
    }
}
