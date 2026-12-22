package eu.kanade.tachiyomi.ui.reader.viewer.pager

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import eu.kanade.tachiyomi.ui.reader.model.ChapterTransition
import eu.kanade.tachiyomi.ui.reader.model.InsertPage
import eu.kanade.tachiyomi.ui.reader.model.ReaderChapter
import eu.kanade.tachiyomi.ui.reader.model.ReaderPage
import eu.kanade.tachiyomi.ui.reader.model.ViewerChapters
import eu.kanade.tachiyomi.ui.reader.viewer.viewerItems

/**
 * Items of a pager, where [ViewerChapters] updates are posted, inverted when the pager [isReversed] reads right to
 * left. Wide pages split in two get an [InsertPage] for their second half, and while it shows [spreads] the pages
 * come two at a time in [PagerSpread]s.
 */
class PagerItems(private val isReversed: Boolean, spreads: Boolean) {

    /**
     * List of currently set items.
     */
    var items: List<Any> by mutableStateOf(emptyList())
        private set

    /**
     * Whether pages are shown two at a time, see [pairPages].
     */
    var spreads = spreads
        private set

    /**
     * Pages found to stand alone in a spread, by chapter id and index: kept while the viewer lives, as whether a
     * page is one is only known once it's decoded.
     */
    private val lonePages = mutableSetOf<Pair<Long, Int>>()

    internal var openingPage: ReaderPage? = null

    /**
     * Holds preprocessed items so they don't get removed when changing chapter
     */
    private var preprocessed: List<InsertPage> = emptyList()

    var nextTransition: ChapterTransition.Next? = null
        private set

    var currentChapter: ReaderChapter? = null
        private set

    /**
     * Updates the items with the given [chapters] while the pager is at [currentPosition], and returns where it must
     * go next.
     */
    fun setChapters(chapters: ViewerChapters, forceTransition: Boolean, currentPosition: Int): Update {
        var insertPageLastPage: InsertPage? = null

        val currPages = chapters.currChapter.pages?.toMutableList()?.also { pages ->
            if (spreads) return@also
            val lastPage = pages.last()

            // Insert preprocessed pages into current page list. Pages of the adjacent chapters are split too, and
            // placed by their index, so only this chapter's belong here.
            preprocessed.filter { it.chapter.chapter.id == chapters.currChapter.chapter.id }
                .sortedByDescending { it.index }
                .forEach { page ->
                    if (lastPage.index == page.index) {
                        insertPageLastPage = page
                    }
                    pages.add(page.index + 1, page)
                }
        }

        val newItems = viewerItems(chapters, forceTransition, currPages).let { if (spreads) spread(it) else it }
        currentChapter = chapters.currChapter
        nextTransition = ChapterTransition.Next(chapters.currChapter, chapters.nextChapter)

        val currentItem = items.getOrNull(currentPosition)

        if (isReversed) {
            newItems.reverse()
        }

        val adjacentChapterIds = setOfNotNull(chapters.prevChapter?.chapter?.id, chapters.nextChapter?.chapter?.id)
        preprocessed = preprocessed.filter { it.chapter.chapter.id in adjacentChapterIds }
        items = newItems

        // The pager only follows the pages it has laid out, so before its first layout it would stay at the same
        // position while pages are added in front, e.g. the next chapter's in right to left, and land in another
        // chapter
        val position = items.indexOf(currentItem).takeIf { it != -1 && it != currentPosition }
        return Update(position, insertPageLastPage)
    }

    /**
     * Adds [newPage], the second half of [currentPage], and returns whether the items changed.
     */
    fun onPageSplit(currentPage: Any?, newPage: InsertPage): Boolean {
        // A holder made before spreads were turned on may still be splitting its page
        if (currentPage !is ReaderPage || spreads) return false

        val currentIndex = items.indexOf(currentPage)

        // Put aside pages of an adjacent chapter until it becomes the current one, so they are not lost on the change
        if (currentPage.chapter.chapter.id != currentChapter?.chapter?.id) {
            val chapterId = newPage.chapter.chapter.id
            if (preprocessed.none { it.chapter.chapter.id == chapterId && it.index == newPage.index }) {
                preprocessed = preprocessed + newPage
            }
            return false
        }

        val placeAtIndex = if (isReversed) currentIndex else currentIndex + 1

        // It will enter a endless cycle of insert pages
        if (isReversed && placeAtIndex - 1 >= 0 && items[placeAtIndex - 1] is InsertPage) {
            return false
        }

        // Same here it will enter a endless cycle of insert pages
        if (items[placeAtIndex] is InsertPage) {
            return false
        }

        items = items.toMutableList().apply { add(placeAtIndex, newPage) }
        return true
    }

    fun cleanupPageSplit() {
        items = items.filterNot { it is InsertPage }
    }

    /**
     * Shows the pages two at a time or not while the pager is at [currentPosition], and returns where it must go to
     * stay on the same page, null when it can't tell.
     */
    fun setSpreads(spreads: Boolean, currentPosition: Int): Int? {
        this.spreads = spreads
        if (spreads) preprocessed = emptyList()
        return regroup(currentPosition)
    }

    /**
     * Takes [pages], found to be spreads already, out of the spreads they were paired in while the pager is at
     * [currentPosition], and returns where it must go to stay on the same page, null when nothing changed.
     */
    fun onPagesAlone(pages: List<ReaderPage>, currentPosition: Int): Int? {
        val added = pages.map { lonePages.add(it.chapter.chapter.id to it.index) }
        if (added.none { it }) return null
        return regroup(currentPosition)
    }

    /**
     * Pairs the pages again after [spreads] or [lonePages] changed, and returns where the item showing the first page
     * of the one at [currentPosition] now is, keeping [openingPage] instead while its spread is visible.
     */
    private fun regroup(currentPosition: Int): Int? {
        val anchor = when (val current = items.getOrNull(currentPosition)) {
            is PagerSpread -> openingPage?.takeIf { it in current } ?: current.first
            else -> current
        } ?: return null
        val readingOrder = (if (isReversed) items.asReversed() else items)
            .flatMap { if (it is PagerSpread) it.pages else listOf(it) }
        val newItems = if (spreads) spread(readingOrder.filterNot { it is InsertPage }) else readingOrder
        items = if (isReversed) newItems.asReversed().toList() else newItems
        return items.indexOfFirst { it == anchor || (it is PagerSpread && anchor is ReaderPage && anchor in it) }
            .takeIf { it != -1 }
    }

    /**
     * [items], in reading order, with each chapter's pages paired, see [pairPages].
     */
    private fun spread(items: List<Any>): MutableList<Any> {
        val spread = mutableListOf<Any>()
        val chapterPages = mutableListOf<ReaderPage>()
        fun pairChapterPages() {
            spread.addAll(pairPages(chapterPages) { (it.chapter.chapter.id to it.index) in lonePages })
            chapterPages.clear()
        }
        items.forEach { item ->
            if (item !is ReaderPage || chapterPages.lastOrNull()?.chapter != item.chapter) pairChapterPages()
            if (item is ReaderPage) chapterPages.add(item) else spread.add(item)
        }
        pairChapterPages()
        return spread
    }

    /**
     * Where the pager goes after the items change: to [position] to stay on the same item, then to [insertPage] at
     * the end of the chapter, which it would skip otherwise.
     */
    class Update(val position: Int?, val insertPage: InsertPage?)
}
