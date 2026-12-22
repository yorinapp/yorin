package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelEpubCssTest {

    @Test
    fun `resolves stylesheet paths against the chapter`() {
        NovelEpubCss.resolve("OEBPS/text/ch1.xhtml", "../styles/main.css") shouldBe "OEBPS/styles/main.css"
        NovelEpubCss.resolve("ch1.xhtml", "style%20one.css?x=1#y") shouldBe "style one.css"
        NovelEpubCss.resolve("a/ch1.xhtml", "https://example.test/x.css") shouldBe null
        NovelEpubCss.resolve("ch1.xhtml", "../../x.css") shouldBe null
    }

    @Test
    fun `collects linked then inline styles`() {
        val html = """
            <html><head>
            <link rel="stylesheet" href="../css/a.css"/><link rel="icon" href="x.png"/>
            <style>p { color: red }</style></head><body><p>Hi</p></body></html>
        """.trimIndent()
        val css = NovelEpubCss.collect(html, "text/ch1.xhtml") { path ->
            if (path == "css/a.css") "p { margin: 0 }".toByteArray() else null
        }
        css shouldBe "p { margin: 0 }\np { color: red }"
        NovelEpubCss.collect("<p>none</p>", "ch.xhtml") { null } shouldBe null
    }
}
