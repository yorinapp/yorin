package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
import app.cash.sqldelight.async.coroutines.awaitAsOneOrNull
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import shiori.domain.novel.model.NovelBookPlace
import shiori.domain.novel.repository.NovelBookPlaceRepository

/**
 * The book takes the page's place ([NovelBookPlace], docs/NOVELS_PLAN.md "Book files" > "Import") over the database.
 * Moved tracks are deleted from the entry and inserted on the book, so the sync triggers see both.
 */
@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelBookPlaceRepositoryImpl(
    private val database: NovelDatabase,
) : NovelBookPlaceRepository {

    override suspend fun afterDownload(webId: Long, bookId: Long, now: Long): NovelBookPlace.Navigate =
        database.transactionWithResult {
            val web = entry(webId)
            val book = entry(bookId)
            if (web == null || book == null) return@transactionWithResult NovelBookPlace.Navigate.STAY
            val (webAfter, bookAfter, navigate) = NovelBookPlace.afterDownload(web, book, now)
            store(web, listOf(web, book), listOf(webAfter, bookAfter))
            navigate
        }

    override suspend fun cleanup(): Int = database.transactionWithResult {
        var moved = 0
        for (webId in database.novelQueries.getFilesOnlyFavoriteIds().awaitAsList()) {
            val web = entry(webId) ?: continue
            if (!web.favorite || !NovelBookPlace.filesOnly(web)) continue
            val prefix = web.url + "#file:"
            val books = database.novelQueries
                .getDownloadedIdsByUrlPrefix(web.sourceId, prefix)
                .awaitAsList()
                .mapNotNull { entry(it) }
                .filter { NovelBookPlace.isFileOf(web, it) }
            if (books.isEmpty()) continue
            val (webAfter, booksAfter) = NovelBookPlace.takePlace(web, books)
            store(web, listOf(web) + books, listOf(webAfter) + booksAfter)
            moved++
        }
        moved
    }

    override suspend fun entry(id: Long): NovelBookPlace.Entry? {
        val novel = database.novelQueries.getById(id).awaitAsOneOrNull() ?: return null
        return NovelBookPlace.Entry(
            id = id,
            sourceId = novel.source_id,
            url = novel.url,
            downloaded = novel.file_path != null,
            chapterCount = database.novel_chapterQueries.countByNovelId(id).awaitAsOne(),
            favorite = novel.favorite,
            dateAdded = novel.date_added,
            categories = database.novel_categoriesQueries.getCategoryIds(id).awaitAsList(),
            tracks = database.novel_trackQueries.getByNovelId(id).awaitAsList()
                .map { NovelBookPlace.Track(it.tracker_id, it.remote_id) },
            details = database.novel_external_idQueries.getByNovelId(id).awaitAsList()
                .firstOrNull { it.provider == NovelBookPlace.DETAILS_PROVIDER }
                ?.let { (_, value) -> value },
        )
    }

    /** Writes what the rules changed: library state, categories, the `details` link and the tracks that moved. */
    private suspend fun store(
        web: NovelBookPlace.Entry,
        before: List<NovelBookPlace.Entry>,
        after: List<NovelBookPlace.Entry>,
    ) {
        val webTracks = database.novel_trackQueries.getByNovelId(web.id).awaitAsList()
        for (new in after) {
            val old = before.firstOrNull { it.id == new.id } ?: continue
            if (old.favorite != new.favorite || old.dateAdded != new.dateAdded) {
                database.novelQueries.setLibraryState(favorite = new.favorite, dateAdded = new.dateAdded, id = new.id)
            }
            if (old.categories != new.categories) {
                database.novel_categoriesQueries.deleteByNovelId(new.id)
                new.categories.forEach { database.novel_categoriesQueries.insert(new.id, it) }
            }
            new.details?.takeIf { it != old.details }?.let {
                database.novel_external_idQueries.upsert(new.id, NovelBookPlace.DETAILS_PROVIDER, it)
            }
            if (new.id == web.id) continue
            for (track in new.tracks) {
                if (old.tracks.any { it.tracker == track.tracker }) continue
                val row = webTracks.firstOrNull { it.tracker_id == track.tracker } ?: continue
                database.novel_trackQueries.delete(web.id, track.tracker)
                database.novel_trackQueries.insert(
                    novelId = new.id,
                    trackerId = row.tracker_id,
                    remoteId = row.remote_id,
                    libraryId = row.library_id,
                    title = row.title,
                    lastChapterRead = row.last_chapter_read,
                    totalChapters = row.total_chapters,
                    status = row.status,
                    score = row.score,
                    remoteUrl = row.remote_url,
                    startDate = row.start_date,
                    finishDate = row.finish_date,
                    private = row.private_,
                )
            }
        }
    }
}
