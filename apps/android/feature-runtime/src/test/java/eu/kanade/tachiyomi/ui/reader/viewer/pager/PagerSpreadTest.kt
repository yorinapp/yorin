package eu.kanade.tachiyomi.ui.reader.viewer.pager

import eu.kanade.tachiyomi.ui.reader.model.ChapterTransition
import eu.kanade.tachiyomi.ui.reader.model.ReaderChapter
import eu.kanade.tachiyomi.ui.reader.model.ReaderPage
import eu.kanade.tachiyomi.ui.reader.model.ViewerChapters
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import org.junit.jupiter.api.Test
import tachiyomi.domain.chapter.model.Chapter

class PagerSpreadTest {

    private fun pages(count: Int) = List(count) { ReaderPage(it) }

    /** The items as page numbers: a spread as both, in reading order. */
    private fun List<Any>.numbers(): List<List<Int>> = map { item ->
        when (item) {
            is PagerSpread -> listOf(item.first.number, item.second.number)
            is ReaderPage -> listOf(item.number)
            else -> emptyList()
        }
    }

    @Test
    fun `the cover is alone and the rest pair up`() {
        pairPages(pages(5)) { false }.numbers() shouldBe listOf(listOf(1), listOf(2, 3), listOf(4, 5))
    }

    @Test
    fun `an odd page out at the end stays alone`() {
        pairPages(pages(6)) { false }.numbers() shouldBe listOf(listOf(1), listOf(2, 3), listOf(4, 5), listOf(6))
    }

    @Test
    fun `a wide page is alone and its partner opens the next spread`() {
        val wide = setOf(3)
        pairPages(pages(6)) { it.index in wide }.numbers() shouldBe
            listOf(listOf(1), listOf(2, 3), listOf(4), listOf(5, 6))

        val earlier = setOf(2)
        pairPages(pages(6)) { it.index in earlier }.numbers() shouldBe
            listOf(listOf(1), listOf(2), listOf(3), listOf(4, 5), listOf(6))
    }

    @Test
    fun `right to left puts the first page on the right`() {
        val (first, second) = pages(3).drop(1)
        PagerSpread(first, second).leftToRight(isReversed = true) shouldBe listOf(second, first)
        PagerSpread(first, second).leftToRight(isReversed = false) shouldBe listOf(first, second)
    }

    @Test
    fun `a spread stands for its second page`() {
        val (first, second) = pages(3).drop(1)
        readerPageOf(PagerSpread(first, second)) shouldBe second
        readerPageOf(first) shouldBe first
    }

    private fun chapter(id: Long, pageCount: Int): ReaderChapter {
        val chapter = ReaderChapter(Chapter.create().copy(id = id, chapterNumber = id.toDouble()))
        chapter.state = ReaderChapter.State.Loaded(List(pageCount) { ReaderPage(it).also { it.chapter = chapter } })
        return chapter
    }

    @Test
    fun `right to left items run backwards`() {
        val chapter = chapter(1, 4)
        val items = PagerItems(isReversed = true, spreads = true)
        items.setChapters(ViewerChapters(chapter, null, null), forceTransition = false, currentPosition = 0)

        items.items.first().shouldBeInstanceOf<ChapterTransition.Next>()
        items.items.last().shouldBeInstanceOf<ChapterTransition.Prev>()
        items.items.numbers().filter { it.isNotEmpty() } shouldBe listOf(listOf(4), listOf(2, 3), listOf(1))
    }

    @Test
    fun `a page found wide is paired again around the page shown`() {
        val chapter = chapter(1, 6)
        val pages = chapter.pages!!
        val items = PagerItems(isReversed = false, spreads = true)
        items.setChapters(ViewerChapters(chapter, null, null), forceTransition = false, currentPosition = 0)
        val shown = items.items.indexOf(PagerSpread(pages[3], pages[4]))

        val position = items.onPagesAlone(listOf(pages[3]), shown)

        items.items.numbers().filter { it.isNotEmpty() } shouldBe
            listOf(listOf(1), listOf(2, 3), listOf(4), listOf(5, 6))
        items.items[position!!] shouldBe pages[3]
        items.onPagesAlone(listOf(pages[3]), position) shouldBe null
    }

    @Test
    fun `wide fifth page stays selected when opening TV spread is split`() {
        for (reversed in listOf(false, true)) {
            val chapter = chapter(4, 8)
            val pages = chapter.pages!!
            val items = PagerItems(isReversed = reversed, spreads = true)
            items.setChapters(ViewerChapters(chapter, null, null), forceTransition = false, currentPosition = 0)
            items.openingPage = pages[4]
            val shown = items.items.indexOf(PagerSpread(pages[3], pages[4]))

            val position = items.onPagesAlone(listOf(pages[4]), shown)!!

            items.items[position] shouldBe pages[4]
        }
    }

    @Test
    fun `late decode outside opening spread keeps the visible page`() {
        val chapter = chapter(4, 8)
        val pages = chapter.pages!!
        val items = PagerItems(isReversed = false, spreads = true)
        items.setChapters(ViewerChapters(chapter, null, null), forceTransition = false, currentPosition = 0)
        items.openingPage = pages[4]
        val shown = items.items.indexOf(PagerSpread(pages[5], pages[6]))

        val position = items.onPagesAlone(listOf(pages[4], pages[6]), shown)!!

        items.items[position] shouldBe pages[5]
    }

    @Test
    fun `turning spreads on and off stays on the page shown`() {
        val chapter = chapter(1, 6)
        val pages = chapter.pages!!
        val items = PagerItems(isReversed = true, spreads = false)
        items.setChapters(ViewerChapters(chapter, null, null), forceTransition = false, currentPosition = 0)

        val spreadPosition = items.setSpreads(true, items.items.indexOf(pages[2]))!!
        items.items[spreadPosition] shouldBe PagerSpread(pages[1], pages[2])

        val pagePosition = items.setSpreads(false, spreadPosition)!!
        items.items[pagePosition] shouldBe pages[1]
        items.items.size shouldBe 8
    }
}
