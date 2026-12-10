package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelBookSearchTest {

    private val html = """
        <html><body>
        <h1>Dusk</h1>
        <p>The lamp was lit at dusk. Café lights; the caf&eacute; was dim.</p>
        <blockquote><p>“Don’t stop”, she said.</p></blockquote>
        <ul><li>First dusk</li></ul>
        </body></html>
    """.trimIndent()

    @Test
    fun `blocks are the innermost block elements`() {
        NovelBookSearch.blocks(html) shouldBe listOf(
            "Dusk",
            "The lamp was lit at dusk. Café lights; the café was dim.",
            "“Don’t stop”, she said.",
            "First dusk",
        )
    }

    @Test
    fun `matching ignores case and accents and counts each hit once`() {
        val hits = NovelBookSearch.hits(html, "DUSK")
        hits.map { it.ordinal } shouldBe listOf(0, 1, 2)
        hits.map { it.hit } shouldBe listOf("Dusk", "dusk", "dusk")
        NovelBookSearch.hits(html, "cafe").size shouldBe 2
    }

    @Test
    fun `curly quotes match straight ones`() {
        NovelBookSearch.hits(html, "don't").size shouldBe 1
    }

    @Test
    fun `short queries match nothing`() {
        NovelBookSearch.valid("a") shouldBe false
        NovelBookSearch.hits(html, "d") shouldBe emptyList()
    }

    @Test
    fun `a snippet keeps context at word edges`() {
        val text = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen " +
            "sixteen seventeen eighteen"
        val start = text.indexOf("nine")
        val (before, hit, after) = NovelBookSearch.snippet(text, start, start + 4, around = 20)
        hit shouldBe "nine"
        (before.startsWith("…")) shouldBe true
        (after.endsWith("…")) shouldBe true
    }

    @Test
    fun `a web novel searches the downloaded chapters and the open one`() {
        val chapters = listOf(
            NovelBookSearch.Chapter(1, "a", true),
            NovelBookSearch.Chapter(2, "b", false),
            NovelBookSearch.Chapter(3, "c", false),
        )
        NovelBookSearch.scope(chapters, all = false, openId = 3).map { it.id } shouldBe listOf(1L, 3L)
        NovelBookSearch.scope(chapters, all = true, openId = null).size shouldBe 3
    }
}
