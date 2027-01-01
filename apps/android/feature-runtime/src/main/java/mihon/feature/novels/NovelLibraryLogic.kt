package mihon.feature.novels

import shiori.domain.library.LibraryPins
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind

/** Filtering and ordering (pinned titles first) of the Novels library (chips Web novel · Light novel · Book · Downloaded · Unread). */
object NovelLibraryLogic {

    /**
     * The kind chips combine with "or" (Web novel + Book shows both), the two state chips with "and".
     * [downloaded] tells whether a novel is readable offline.
     */
    fun filter(
        items: List<LibraryNovel>,
        filters: Set<NovelLibraryFilter>,
        categoryId: Long?,
        downloaded: (LibraryNovel) -> Boolean,
    ): List<LibraryNovel> {
        val kinds = buildSet {
            if (NovelLibraryFilter.WEB in filters) add(NovelKind.WEB)
            if (NovelLibraryFilter.LIGHT in filters) add(NovelKind.LIGHT)
            if (NovelLibraryFilter.BOOK in filters) add(NovelKind.BOOK)
        }
        return items.filter { item ->
            (kinds.isEmpty() || item.novel.kind in kinds) &&
                (NovelLibraryFilter.UNREAD !in filters || item.unread > 0) &&
                (NovelLibraryFilter.DOWNLOADED !in filters || downloaded(item)) &&
                (categoryId == null || categoryId in item.categoryIds)
        }
    }

    fun sort(items: List<LibraryNovel>, sort: NovelLibrarySort, descending: Boolean): List<LibraryNovel> {
        val sorted = when (sort) {
            NovelLibrarySort.TITLE -> items.sortedBy { it.novel.title.lowercase() }
            NovelLibrarySort.LAST_READ -> items.sortedByDescending { it.lastRead }
            NovelLibrarySort.DATE_ADDED -> items.sortedByDescending { it.novel.dateAdded }
            NovelLibrarySort.UNREAD -> items.sortedByDescending { it.unread }
        }
        // Title reads A to Z by default; the others read newest or most first.
        val naturalDescending = sort != NovelLibrarySort.TITLE
        return LibraryPins.pinnedFirst(if (descending == naturalDescending) sorted else sorted.reversed()) {
            it.pinnedAt
        }
    }

    /** The badge on a cover: "Ch. 48/312" for a chapter list, "62%" for a book; null when nothing was read. */
    fun badge(item: LibraryNovel): Badge? = when {
        // Under half a percent rounds to "0%", which says nothing: no badge yet.
        NovelIds.isBookEntry(item.novel) -> NovelReadingMath.percent(item.progress).takeIf { it > 0 }
            ?.let { Badge.Percent(it) }
        item.readCount > 0 && item.totalChapters > 0 -> Badge.Chapters(item.readCount, item.totalChapters)
        else -> null
    }

    sealed interface Badge {
        data class Percent(val value: Int) : Badge
        data class Chapters(val read: Long, val total: Long) : Badge
    }
}
