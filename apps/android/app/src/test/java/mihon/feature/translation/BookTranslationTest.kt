package mihon.feature.translation

import kotlinx.coroutines.test.runTest
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import yorin.core.translation.DeviceTranslator
import yorin.core.translation.TranslationBookBlock
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationEngine

class BookTranslationTest {
    private val device = object : DeviceTranslator {
        override val engineId = "fake"
        override suspend fun translate(texts: List<String>, source: String, target: String) = texts.map { "T:$it" }
    }

    private class FakePage(val blocks: List<TranslationBookBlock>) : BookPage {
        val applied = mutableMapOf<Int, String>()
        var show = ""
        var rtl = false
        override suspend fun blocks() = blocks
        override fun apply(translated: Map<Int, String>, show: String, rtl: Boolean) {
            applied.putAll(translated)
            this.show = show
            this.rtl = rtl
        }
    }

    private val blocks = listOf(
        TranslationBookBlock(0, "h1", "Title", "Title"),
        TranslationBookBlock(1, "p", "One <b>bold</b>", "One <b>bold</b>"),
        TranslationBookBlock(2, "img", "", ""),
        TranslationBookBlock(3, "p", "Two & more", "Two &amp; more"),
    )

    @Test
    fun translatesEveryTextBlockKeepsMarkupAndSkipsImages() = runTest {
        val page = FakePage(blocks)
        val book = BookTranslation(TranslationEngine(OkHttpClient(), device = device), "translated", { 1 }, this, page)
        book.onPosition(1)
        book.start(TranslationConfig("device", "auto", "ar"))
        testScheduler.advanceUntilIdle()
        assertEquals(setOf(0, 1, 3), page.applied.keys)
        assertTrue(page.applied.getValue(1).contains("<b>"))
        assertTrue(page.applied.getValue(3).contains("&amp;"))
        assertTrue(page.rtl)
        assertTrue(book.state.complete)
        assertEquals(4, book.state.upTo)
    }

    @Test
    fun theAheadWindowComesFirst() {
        val order = yorin.core.translation.TranslationBooks.aheadWindow(blocks, 1, emptySet(), 1)
        assertEquals(listOf(1, 3), order)
    }
}
