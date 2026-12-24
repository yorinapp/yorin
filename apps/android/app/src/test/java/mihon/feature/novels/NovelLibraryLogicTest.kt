package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelKind

class NovelLibraryLogicTest {

    private fun item(
        title: String,
        kind: NovelKind = NovelKind.WEB,
        unread: Long = 0,
        read: Long = 0,
        total: Long = 10,
        progress: Double = 0.0,
        lastRead: Long = 0,
        categories: List<Long> = emptyList(),
        pinnedAt: Long = 0,
    ) = LibraryNovel(
        novel = Novel.create(1, title, title, kind).let {
            // A book is an entry with a file; the kind tag alone makes none
            if (kind == NovelKind.BOOK) it.copy(fileSha256 = "ab", filePath = "books/ab.epub") else it
        },
        unread = unread,
        readCount = read,
        totalChapters = total,
        lastRead = lastRead,
        latestFetch = 0,
        categoryIds = categories,
        newChapters = 0,
        progress = progress,
        pinnedAt = pinnedAt,
    )

    private val items = listOf(
        item("Beta", NovelKind.WEB, unread = 3),
        item("alpha", NovelKind.BOOK, unread = 0),
        item("Gamma", NovelKind.LIGHT, unread = 1, categories = listOf(7)),
    )

    @Test
    fun `kind chips combine with or and state chips with and`() {
        val kinds = setOf(NovelLibraryFilter.WEB, NovelLibraryFilter.BOOK)
        NovelLibraryLogic.filter(items, kinds, null) { false }.map { it.novel.title } shouldBe listOf("Beta", "alpha")
        NovelLibraryLogic.filter(items, kinds + NovelLibraryFilter.UNREAD, null) { false }
            .map { it.novel.title } shouldBe listOf("Beta")
        NovelLibraryLogic.filter(items, setOf(NovelLibraryFilter.DOWNLOADED), null) { it.novel.title == "Gamma" }
            .map { it.novel.title } shouldBe listOf("Gamma")
    }

    @Test
    fun `a category keeps only its novels`() {
        NovelLibraryLogic.filter(items, emptySet(), 7) { false }.map { it.novel.title } shouldBe listOf("Gamma")
    }

    @Test
    fun `title sorts A to Z, the rest most first, and descending flips them`() {
        NovelLibraryLogic.sort(items, NovelLibrarySort.TITLE, false).map { it.novel.title } shouldBe
            listOf("alpha", "Beta", "Gamma")
        NovelLibraryLogic.sort(items, NovelLibrarySort.TITLE, true).map { it.novel.title } shouldBe
            listOf("Gamma", "Beta", "alpha")
        NovelLibraryLogic.sort(items, NovelLibrarySort.UNREAD, true).map { it.novel.title } shouldBe
            listOf("Beta", "Gamma", "alpha")
        NovelLibraryLogic.sort(items, NovelLibrarySort.UNREAD, false).map { it.novel.title } shouldBe
            listOf("alpha", "Gamma", "Beta")
    }

    @Test
    fun `the badge is chapters read for lists and percent for books`() {
        NovelLibraryLogic.badge(item("a", read = 48, total = 312)) shouldBe NovelLibraryLogic.Badge.Chapters(48, 312)
        NovelLibraryLogic.badge(item("b", NovelKind.BOOK, progress = 0.62)) shouldBe NovelLibraryLogic.Badge.Percent(62)
        NovelLibraryLogic.badge(item("d", NovelKind.BOOK, progress = 0.003)) shouldBe null
        NovelLibraryLogic.badge(item("c")) shouldBe null
        // Tagged "Book" by the user but still a chapter list
        NovelLibraryLogic.badge(
            item("e", NovelKind.BOOK, read = 3, total = 9).let {
                it.copy(novel = it.novel.copy(fileSha256 = null, filePath = null))
            },
        ) shouldBe
            NovelLibraryLogic.Badge.Chapters(3, 9)
    }

    @Test
    fun `pinned novels come first in every sort, the latest pin on top`() {
        val pinned = items + item("Delta", pinnedAt = 100) + item("Zeta", pinnedAt = 200)
        NovelLibraryLogic.sort(pinned, NovelLibrarySort.TITLE, false).map { it.novel.title } shouldBe
            listOf("Zeta", "Delta", "alpha", "Beta", "Gamma")
        NovelLibraryLogic.sort(pinned, NovelLibrarySort.TITLE, true).map { it.novel.title } shouldBe
            listOf("Zeta", "Delta", "Gamma", "Beta", "alpha")
        NovelLibraryLogic.sort(pinned, NovelLibrarySort.UNREAD, false).map { it.novel.title }.take(2) shouldBe
            listOf("Zeta", "Delta")
    }
}
