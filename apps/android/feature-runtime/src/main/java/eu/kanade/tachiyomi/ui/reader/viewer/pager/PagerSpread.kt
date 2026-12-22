package eu.kanade.tachiyomi.ui.reader.viewer.pager

import eu.kanade.tachiyomi.ui.reader.model.ReaderPage

/**
 * Two pages of a chapter a pager shows side by side, [first] the one read first.
 */
data class PagerSpread(val first: ReaderPage, val second: ReaderPage) {

    val pages: List<ReaderPage>
        get() = listOf(first, second)

    operator fun contains(page: ReaderPage): Boolean = page == first || page == second

    /**
     * The pages from left to right: reading right to left the first one is on the right.
     */
    fun leftToRight(isReversed: Boolean): List<ReaderPage> = if (isReversed) listOf(second, first) else pages
}

/**
 * What a pager shows for one chapter's [pages], in reading order: the first page alone as the cover, then the rest in
 * [PagerSpread]s. A page that [isAlone], a spread already, takes one to itself and its partner opens the next; a
 * page left without a partner stays alone.
 */
fun pairPages(pages: List<ReaderPage>, isAlone: (ReaderPage) -> Boolean): List<Any> {
    val items = mutableListOf<Any>()
    var pending: ReaderPage? = null
    for (page in pages) {
        val partner = pending
        when {
            page.index == 0 || isAlone(page) -> {
                partner?.let(items::add)
                pending = null
                items.add(page)
            }
            partner == null -> pending = page
            else -> {
                items.add(PagerSpread(partner, page))
                pending = null
            }
        }
    }
    pending?.let(items::add)
    return items
}

/**
 * The page a pager [item] stands for when the reader is told where it is: a spread's second, so reaching the last
 * spread finishes the chapter. Null for a chapter transition.
 */
fun readerPageOf(item: Any?): ReaderPage? = when (item) {
    is PagerSpread -> item.second
    is ReaderPage -> item
    else -> null
}
