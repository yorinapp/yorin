package yorin.core.translation

import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.Test

/** Calls the real Google endpoint; runs only with YORIN_TRANSLATION_LIVE=1. */
class TranslationLiveTest {
    private val config = TranslationConfig("online", "auto", "en")

    @Test
    fun spanishSubtitleFileKeepsCountTimingsAndTags() = runBlocking {
        assumeTrue(System.getenv("YORIN_TRANSLATION_LIVE") == "1")
        val srt = """
            1
            00:00:01,000 --> 00:00:03,000
            <i>Buenos días, amigos.</i>

            2
            00:00:03,500 --> 00:00:06,000
            ¿Dónde está la biblioteca?
            Está cerca del río.

            3
            00:00:07,000 --> 00:00:09,000
            {\an8}<b>Gracias</b> por venir hoy.

            4
            00:00:10,000 --> 00:00:12,000
            El gato duerme sobre la mesa.
        """.trimIndent() + "\n"
        val file = TranslationSubtitleFile(srt, TranslationFormat.SRT)
        val segments = file.cues.map { TranslationSegments.protect(it, TranslationFormat.SRT) }
        val result = TranslationEngine(OkHttpClient()).translate(
            segments.map { it.text },
            config,
            TranslationContentKind.SUBTITLES,
        )
        println("LIVE failure=${result.failure?.message} texts=${result.texts}")
        assertTrue(result.complete, result.failure?.message)
        val out = file.write(
            segments.indices.map {
                TranslationSegments.restore(segments[it], result.texts[it]!!, TranslationFormat.SRT)
            },
        )
        println("LIVE SRT:\n$out")
        assertEquals(4, TranslationSubtitleFile(out, TranslationFormat.SRT).cues.size)
        assertTrue("00:00:03,500 --> 00:00:06,000" in out)
        assertTrue("{\\an8}" in out)
        assertTrue("<i>" in out && "</i>" in out)
        assertTrue(out.contains("morning", true) || out.contains("friends", true))
    }

    @Test
    fun japaneseBookParagraphsKeepTheirMarkup() = runBlocking {
        assumeTrue(System.getenv("YORIN_TRANSLATION_LIVE") == "1")
        val html = listOf(
            "<p>吾輩は猫である。名前はまだ無い。</p>",
            "<p>どこで生れたかとんと見当がつかぬ。<em>何でも</em>薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。</p>",
        )
        val segments = html.map { TranslationSegments.protect(it, TranslationFormat.HTML) }
        val result = TranslationEngine(OkHttpClient()).translate(
            segments.map { it.text },
            TranslationConfig("online", "ja", "en"),
            TranslationContentKind.BOOK,
        )
        println("LIVE book=${result.texts}")
        assertTrue(result.complete, result.failure?.message)
        val restored = segments.indices.map {
            TranslationSegments.restore(segments[it], result.texts[it]!!, TranslationFormat.HTML)
        }
        println("LIVE html=$restored")
        assertTrue(restored.all { it.startsWith("<p>") && it.endsWith("</p>") })
        assertTrue(restored[0].contains("cat", true))
    }
}
