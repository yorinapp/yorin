package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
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
import shiori.domain.library.LibraryPins
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelDetails
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.repository.NovelRepository

@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelRepositoryImpl(
    private val database: NovelDatabase,
) : NovelRepository {

    override suspend fun getById(id: Long): Novel? =
        database.novelQueries.getById(id).awaitAsOneOrNull()?.toDomain()

    override suspend fun getBySourceAndUrl(sourceId: Long, url: String): Novel? =
        database.novelQueries.getBySourceAndUrl(sourceId, url).awaitAsOneOrNull()?.toDomain()

    override suspend fun getByFileSha256(sha256: String): Novel? =
        database.novelQueries.getByFileSha256(sha256).awaitAsList().firstOrNull()?.toDomain()

    override suspend fun networkToLocal(novel: Novel): Novel = database.transactionWithResult {
        val stored = database.novelQueries.getBySourceAndUrl(novel.sourceId, novel.url).awaitAsOneOrNull()
        when {
            stored == null -> novel.copy(id = insert(novel))
            stored.cover_url == null && novel.coverUrl != null -> {
                database.novelQueries.setCoverUrl(novel.coverUrl, stored._id)
                stored.toDomain().copy(coverUrl = novel.coverUrl)
            }
            else -> stored.toDomain()
        }
    }

    override suspend fun moveSource(from: Long, to: Long) = database.transaction {
        val old = database.novelQueries.getBySource(from).awaitAsList()
        if (old.isEmpty()) return@transaction
        // Not the user's changes: nothing is stamped for sync, the existing stamps move with their novels
        database.novel_syncQueries.setSuppressed(1)
        old.forEach { novel ->
            val other = database.novelQueries.getBySourceAndUrl(to, novel.url).awaitAsOneOrNull()
            if (other != null) {
                val empty = listOf(other._id, novel._id)
                    .firstOrNull { !database.novelQueries.hasUserData(it).awaitAsOne() }
                    ?: return@forEach
                database.novelQueries.delete(empty)
                if (empty == novel._id) return@forEach
            }
            database.novelQueries.setSource(to, novel._id)
            val oldKey = "$from\n${novel.url}"
            database.novel_syncQueries.rekeyChanges(to.toString(), oldKey)
            database.novel_syncQueries.rekeyPositions(to.toString(), oldKey)
        }
        database.novel_syncQueries.setSuppressed(0)
    }

    override suspend fun updateWithDetails(id: Long, details: NovelDetails, now: Long): Novel? {
        val novel = getById(id) ?: return null
        val updated = novel.copy(
            title = details.title ?: novel.title,
            author = details.author ?: novel.author,
            artist = details.artist ?: novel.artist,
            description = details.description ?: novel.description,
            genre = details.genres ?: novel.genre,
            status = details.status ?: novel.status,
            coverUrl = details.coverUrl ?: novel.coverUrl,
            initialized = true,
            lastUpdate = now,
        )
        update(updated)
        return updated
    }

    override suspend fun save(novel: Novel): Novel {
        if (novel.id < 0) return novel.copy(id = insert(novel))
        update(novel)
        return novel
    }

    override suspend fun setFavorite(id: Long, favorite: Boolean, categoryIds: List<Long>, now: Long) {
        database.transaction {
            database.novelQueries.setFavorite(favorite = favorite, now = now, id = id)
            database.novel_categoriesQueries.deleteByNovelId(id)
            if (favorite) categoryIds.distinct().forEach { database.novel_categoriesQueries.insert(id, it) }
        }
    }

    override suspend fun delete(id: Long) {
        database.novelQueries.delete(id)
    }

    override suspend fun getLibrary(kinds: Set<NovelKind>?): List<LibraryNovel> =
        libraryQuery(kinds).awaitAsList().map { it.toLibraryNovel() }

    override fun getLibraryAsFlow(kinds: Set<NovelKind>?): Flow<List<LibraryNovel>> =
        libraryQuery(kinds).asFlow().mapToList(Dispatchers.IO).map { rows -> rows.map { it.toLibraryNovel() } }

    override suspend fun setExternalIds(novelId: Long, ids: Map<String, String>) {
        database.transaction {
            ids.forEach { (provider, value) -> database.novel_external_idQueries.upsert(novelId, provider, value) }
        }
    }

    override suspend fun getExternalIds(novelId: Long): Map<String, String> =
        database.novel_external_idQueries.getByNovelId(novelId).awaitAsList().associate { (provider, value) ->
            provider to
                value
        }

    override suspend fun setPinned(ids: List<Long>, pinnedAt: Long) {
        val at = LibraryPins.pinnedAt(pinnedAt)
        database.transaction {
            ids.forEach { id ->
                if (at > 0) database.novel_pinQueries.setPin(at, id) else database.novel_pinQueries.deletePin(id)
            }
        }
    }

    private fun libraryQuery(kinds: Set<NovelKind>?) = database.novelQueries.getLibrary(
        allKinds = kinds == null,
        kinds = kinds.orEmpty().map { it.value },
    )

    private suspend fun insert(novel: Novel): Long = database.novelQueries.insert(
        sourceId = novel.sourceId,
        url = novel.url,
        title = novel.title,
        author = novel.author,
        artist = novel.artist,
        description = novel.description,
        genre = novel.genre.toGenreText(),
        status = novel.status,
        coverUrl = novel.coverUrl,
        kind = novel.kind.value,
        favorite = novel.favorite,
        dateAdded = novel.dateAdded,
        lastUpdate = novel.lastUpdate,
        initialized = novel.initialized,
        viewerFlags = novel.viewerFlags,
        chapterFlags = novel.chapterFlags,
        filePath = novel.filePath,
        fileSha256 = novel.fileSha256,
    ).awaitAsOne()

    private suspend fun update(novel: Novel) {
        database.novelQueries.update(
            title = novel.title,
            author = novel.author,
            artist = novel.artist,
            description = novel.description,
            genre = novel.genre.toGenreText(),
            status = novel.status,
            coverUrl = novel.coverUrl,
            kind = novel.kind.value,
            favorite = novel.favorite,
            dateAdded = novel.dateAdded,
            lastUpdate = novel.lastUpdate,
            initialized = novel.initialized,
            viewerFlags = novel.viewerFlags,
            chapterFlags = novel.chapterFlags,
            filePath = novel.filePath,
            fileSha256 = novel.fileSha256,
            id = novel.id,
        )
    }

    private fun GetLibrary.toLibraryNovel(): LibraryNovel {
        val novel = Novel(
            id = _id,
            sourceId = source_id,
            url = url,
            title = title,
            author = author,
            artist = artist,
            description = description,
            genre = genre.toGenreList(),
            status = status,
            coverUrl = cover_url,
            kind = NovelKind.from(kind),
            favorite = favorite,
            dateAdded = date_added,
            lastUpdate = last_update,
            initialized = initialized,
            viewerFlags = viewer_flags,
            chapterFlags = chapter_flags,
            filePath = file_path,
            fileSha256 = file_sha256,
        )
        return LibraryNovel(
            novel = novel,
            unread = unread,
            readCount = read_count,
            totalChapters = total,
            lastRead = last_read ?: 0,
            latestFetch = latest_fetch ?: 0,
            categoryIds = category_ids?.split(',')?.mapNotNull { it.toLongOrNull() }.orEmpty(),
            newChapters = new_chapters,
            progress = if (total > 0) minOf(1.0, (read_count + partial) / total) else 0.0,
            pinnedAt = pinned_at,
        )
    }
}
