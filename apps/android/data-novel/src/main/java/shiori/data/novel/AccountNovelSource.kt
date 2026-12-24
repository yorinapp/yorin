package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
import app.cash.sqldelight.async.coroutines.awaitAsOneOrNull
import app.cash.sqldelight.coroutines.asFlow
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import java.util.UUID

/** The novel library as the Yorin account sync reads and writes it. */
@Inject
@SingleIn(AppScope::class)
class AccountNovelSource(private val database: NovelDatabase) {

    private val q get() = database.novel_accountQueries

    data class Title(
        val id: Long,
        val sourceId: Long,
        val url: String,
        val title: String,
        val cover: String?,
        val favorite: Boolean,
        val dateAdded: Long,
        /** `NovelKind.value`. */
        val kind: Long,
        /** When it was pinned to the top of the library (ms), 0 = not pinned. */
        val pinnedAt: Long = 0,
    )

    data class Chapter(
        val id: Long,
        val novelId: Long,
        val url: String,
        val name: String,
        val number: Double,
        val read: Boolean,
        val locator: String?,
        val progress: Double,
        /** The history time, 0 when the chapter has no history entry. */
        val readAt: Long,
    )

    data class Category(val id: Long, val name: String, val order: Long)

    /** Novels in the library or with reading progress. */
    suspend fun titles(): List<Title> {
        val pins = pins()
        return q.accountTitles().awaitAsList().map {
            Title(
                it._id, it.source_id, it.url, it.title, it.cover_url, it.favorite, it.date_added, it.kind,
                pins[it._id] ?: 0,
            )
        }
    }

    suspend fun title(sourceId: Long, url: String): Title? =
        q.accountTitle(sourceId, url).awaitAsOneOrNull()?.let {
            Title(
                it._id, it.source_id, it.url, it.title, it.cover_url, it.favorite, it.date_added, it.kind,
                database.novel_pinQueries.getPin(it._id).awaitAsOneOrNull() ?: 0,
            )
        }

    private suspend fun pins(): Map<Long, Long> =
        database.novel_pinQueries.getPins().awaitAsList().associate { it.novel_id to it.pinned_at }

    /** Pins a novel in the library at [pinnedAt] (ms), or unpins it (0). */
    suspend fun setPin(novelId: Long, pinnedAt: Long) {
        if (pinnedAt > 0) {
            database.novel_pinQueries.setPin(pinnedAt, novelId)
        } else {
            database.novel_pinQueries.deletePin(novelId)
        }
    }

    suspend fun chapters(novelIds: Collection<Long>): List<Chapter> = novelIds.chunked(500).flatMap { ids ->
        q.accountChapters(ids).awaitAsList().map {
            Chapter(it._id, it.novel_id, it.url, it.name, it.number, it.read, it.locator, it.progress, it.history_at)
        }
    }

    suspend fun chapters(novelId: Long, urls: Collection<String>): List<Chapter> = urls.chunked(500).flatMap { part ->
        q.accountChaptersByUrl(novelId, part).awaitAsList().map {
            Chapter(it._id, it.novel_id, it.url, it.name, it.number, it.read, it.locator, it.progress, it.history_at)
        }
    }

    suspend fun categories(): List<Category> =
        q.accountCategories().awaitAsList().map { Category(it._id, it.name, it.sort) }

    /** Category names by novel. */
    suspend fun titleCategories(): Map<Long, List<String>> =
        q.accountTitleCategories().awaitAsList().groupBy({ it.novel_id }, { it.name })

    /** AniList, MAL, Hardcover, Open Library and ISBN ids by novel. */
    suspend fun externalIds(): Map<Long, Map<String, String>> =
        q.accountExternalIds().awaitAsList().groupBy { it.novel_id }
            .mapValues { (_, rows) -> rows.associate { it.provider to it.value_ } }

    /** Fires on any change to novels, chapters, history or categories. */
    fun changes(): Flow<Unit> = merge(
        q.accountSignalNovel().asFlow(),
        q.accountSignalChapter().asFlow(),
        q.accountSignalHistory().asFlow(),
        q.accountSignalCategory().asFlow(),
        q.accountSignalNovelCategory().asFlow(),
        database.novel_pinQueries.signalPins().asFlow(),
    ).map { }

    suspend fun <T> transaction(block: suspend AccountNovelSource.() -> T): T =
        database.transactionWithResult { this@AccountNovelSource.block() }

    /**
     * A novel the cloud has in the library and this device hasn't seen yet. Its kind is the row's [novelKind], else
     * inferred ([NovelIds.syncKind]) with this device's OPDS servers as [bookSources].
     */
    suspend fun insert(
        sourceId: Long,
        url: String,
        title: String,
        cover: String?,
        dateAdded: Long,
        novelKind: String? = null,
        bookSources: Set<Long> = emptySet(),
    ): Long {
        val sibling = q.accountSourceKind(sourceId).awaitAsOneOrNull()?.let(NovelKind::from)
        val kind = NovelIds.syncKind(novelKind, sourceId, url, sibling, bookSources)
        // A book comes without its file: the hash is kept so importing the same file again finds it
        val sha = url.removePrefix("sha256:").takeIf { kind == NovelKind.BOOK && url.startsWith("sha256:") }
        q.accountInsert(sourceId, url, title, cover, kind.value, dateAdded, sha)
        return q.accountInsertedId().awaitAsOne()
    }

    suspend fun setFavorite(id: Long, favorite: Boolean, dateAdded: Long) =
        q.accountSetFavorite(favorite, dateAdded, id)

    /** Fills in a title and cover the device doesn't know yet. */
    suspend fun fill(id: Long, title: String, cover: String?) {
        if (title.isNotEmpty()) q.accountFillTitle(title, id)
        if (cover != null) q.accountFillCover(cover, id)
    }

    suspend fun addExternalId(novelId: Long, provider: String, value: String) =
        q.accountAddExternalId(novelId, provider, value)

    suspend fun setCategories(novelId: Long, categoryIds: List<Long>) {
        q.accountClearCategories(novelId)
        categoryIds.forEach { q.accountAddCategory(novelId, it) }
    }

    /** The category of that name (any case), created when missing. */
    suspend fun categoryId(name: String): Long {
        val key = name.trim().lowercase()
        q.accountCategoryByName(key).awaitAsOneOrNull()?.let { return it }
        q.accountInsertCategory(name.trim(), UUID.randomUUID().toString().lowercase())
        return q.accountCategoryByName(key).awaitAsOne()
    }

    suspend fun updateCategory(id: Long, name: String, order: Long?) {
        q.accountUpdateCategory(name, id)
        if (order != null) q.accountSetCategorySort(order, id)
    }

    suspend fun deleteCategory(id: Long) = q.accountDeleteCategory(id)

    /** A chapter takes another device's read mark, locator and progress together. */
    suspend fun setChapter(id: Long, read: Boolean, locator: String?, progress: Double) =
        q.accountSetChapter(read, locator, progress, id)

    suspend fun setRead(id: Long, read: Boolean) = q.accountSetRead(read, id)

    /** Records [lastRead] as the chapter's history time unless this device read it later. */
    suspend fun setLastRead(id: Long, lastRead: Long) = q.accountSetLastRead(id, lastRead)
}
