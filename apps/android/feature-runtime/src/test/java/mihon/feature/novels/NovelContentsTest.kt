package mihon.feature.novels

import io.kotest.matchers.shouldBe
import mihon.core.archive.EpubTocEntry
import mihon.feature.novels.NovelContents.ChapterRef
import mihon.feature.novels.NovelContents.ReadState
import org.junit.jupiter.api.Test

class NovelContentsTest {

    private fun entry(title: String, href: String, level: Int, children: List<EpubTocEntry> = emptyList()) =
        EpubTocEntry(title, href, level, children)

    private fun chap(id: Long, url: String, read: Boolean, progress: Double, words: Int) =
        ChapterRef(id, url, read, progress, id.toInt(), words)

    @Test
    fun `toc entries map to spine chapters with states`() {
        val toc = listOf(
            entry("Part one", "", 1, listOf(entry("Dusk", "t/a.xhtml", 2), entry("The Stair", "t/b.xhtml#s", 2))),
            entry("A Letter", "t/c.xhtml", 1),
            entry("Elsewhere", "t/zzz.xhtml", 1),
        )
        val chapters = listOf(
            chap(1, "t/a.xhtml", true, 1.0, 100),
            chap(2, "t/b.xhtml", false, 0.0, 200),
            chap(3, "t/c.xhtml", false, 0.4, 300),
        )
        val tree = NovelContents.fromToc(toc, chapters)
        tree.size shouldBe 3
        val part = tree[0]
        part.chapterId shouldBe null
        part.words shouldBe 300
        part.readState shouldBe ReadState.UNREAD
        part.children[0].readState shouldBe ReadState.READ
        part.children[1].chapterId shouldBe 2L
        tree[1].readState shouldBe ReadState.CURRENT
        tree[1].progress shouldBe 0.4
        // A page outside the spine has no chapter.
        tree[2].chapterId shouldBe null
    }

    @Test
    fun `a file listed twice counts once and a finished part is read`() {
        val toc = listOf(
            entry("Part", "", 1, listOf(entry("One", "a.xhtml", 2), entry("One, later", "a.xhtml#x", 2))),
        )
        val tree = NovelContents.fromToc(toc, listOf(chap(1, "a.xhtml", true, 1.0, 50)))
        tree[0].words shouldBe 50
        tree[0].children[1].words shouldBe 0
        tree[0].readState shouldBe ReadState.READ
    }

    @Test
    fun `deep levels fold into their parent`() {
        val deep = entry(
            "L1",
            "a.xhtml",
            1,
            listOf(entry("L2", "b.xhtml", 2, listOf(entry("L3", "c.xhtml", 3, listOf(entry("L4", "d.xhtml", 4)))))),
        )
        val tree = NovelContents.fromToc(listOf(deep), emptyList())
        tree[0].children[0].children[0].level shouldBe 3
        tree[0].children[0].children[0].children shouldBe emptyList()
    }

    @Test
    fun `no toc falls back to the spine`() {
        val tree = NovelContents.build(
            emptyList(),
            listOf(chap(7, "a.xhtml", false, 0.0, 10), chap(8, "b.xhtml", true, 1.0, 10)),
        )
        tree[0].title shouldBe "Section 7"
        tree[0].section shouldBe 7
        tree[1].readState shouldBe ReadState.READ
        NovelContents.build(emptyList(), emptyList()) shouldBe emptyList()
    }

    @Test
    fun `rows are the tree in reading order with minutes and the current entry`() {
        val toc = listOf(
            entry("Part one", "", 1, listOf(entry("Dusk", "a.xhtml", 2), entry("The Stair", "b.xhtml", 2))),
            entry("A Letter", "c.xhtml", 1),
        )
        val chapters = listOf(
            chap(1, "a.xhtml", true, 1.0, 460),
            chap(2, "b.xhtml", false, 0.5, 5),
            chap(3, "c.xhtml", false, 0.0, 0),
        )
        val rows = NovelContents.rows(NovelContents.fromToc(toc, chapters), currentId = 2, wordsPerMinute = 230.0)
        rows.map { it.title } shouldBe listOf("Part one", "Dusk", "The Stair", "A Letter")
        rows.map { it.level } shouldBe listOf(1, 2, 2, 1)
        rows.map { it.minutes } shouldBe listOf(2, 2, 1, null)
        rows.map { it.current } shouldBe listOf(false, false, true, false)
        NovelContents.rows(NovelContents.fromToc(toc, chapters), 2, 230.0, "STAIR").map { it.title } shouldBe
            listOf("The Stair")
    }

    @Test
    fun `the scrubber lays chapters end to end by their words`() {
        val segments = NovelContents.segments(
            listOf(1L to "A", 2L to "B", 3L to "C"),
            { id -> if (id == 3L) null else id.toInt() * 100 },
            fallback = 100,
        )
        // 100 + 200 + 100 (fallback) = 400
        segments[1].start shouldBe 0.25
        segments[1].end shouldBe 0.75
        NovelContents.toBook(segments, 2, 0.5) shouldBe 0.5
        NovelContents.toBook(segments, 99, 0.5) shouldBe 0.0
        val at = NovelContents.fromBook(segments, 0.8)!!
        at.first.id shouldBe 3L
        (kotlin.math.abs(at.second - 0.2) < 1e-9) shouldBe true
        NovelContents.fromBook(segments, 1.0)!!.first.id shouldBe 3L
        NovelContents.fromBook(emptyList(), 0.5) shouldBe null
        NovelContents.ticks(segments) shouldBe listOf(0.25, 0.75)
    }
}
