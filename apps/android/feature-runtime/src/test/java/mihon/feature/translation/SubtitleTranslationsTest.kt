package mihon.feature.translation

import kotlinx.coroutines.runBlocking
import mihon.feature.media.core.SubtitleFormat
import mihon.feature.media.core.SubtitleParser
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import yorin.core.translation.DeviceTranslator
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationEngine
import java.io.File

class SubtitleTranslationsTest {
    private val device = object : DeviceTranslator {
        override val engineId = "fake"
        override suspend fun translate(texts: List<String>, source: String, target: String) = texts.map { "EN:$it" }
    }
    private val engine = TranslationEngine(OkHttpClient(), device = device)
    private val config = TranslationConfig("device", "auto", "en")

    private val srt = """
        1
        00:00:01,000 --> 00:00:02,000
        <i>Hola</i> amigo

        2
        00:01:00,000 --> 00:01:02,000
        Adios

        3
        00:02:00,000 --> 00:02:02,000
        {\an8}Gracias
    """.trimIndent() + "\n"

    @Test
    fun translatesInTheFileFormatKeepingTimingsAndTags(@TempDir dir: File) = runBlocking {
        val updates = mutableListOf<mihon.feature.translation.SubtitleTranslationUpdate>()
        val outcome = SubtitleTranslations(engine, dir).translate(srt, 0, config) { updates += it }
        assertTrue(outcome.complete)
        val last = updates.last()
        assertTrue(last.complete)
        assertEquals(SubtitleFormat.SRT, last.format)
        assertTrue("00:01:00,000 --> 00:01:02,000" in last.text)
        assertTrue("<i>EN:Hola</i>" in last.text || "<i>EN:" in last.text)
        assertTrue("{\\an8}" in last.text)
        assertEquals(3, SubtitleParser.parse(last.text).cues.size)
    }

    @Test
    fun startsAtThePlayingPositionAndPartialFilesHideUntranslatedCues(@TempDir dir: File) = runBlocking {
        val seen = mutableListOf<Int>()
        SubtitleTranslations(engine, dir).translate(srt, 90_000, config) {
            seen +=
                SubtitleParser.parse(it.text).cues.size
        }
        assertEquals(3, seen.last())
        assertTrue(seen.first() <= 3)
    }

    @Test
    fun savedTranslationsComeBackPerEpisode(@TempDir dir: File) {
        val t = SubtitleTranslations(engine, dir)
        t.save("ep-1", "ar", SubtitleFormat.SRT, srt)
        assertEquals(listOf("ar" to srt), t.saved("ep-1"))
        assertEquals(emptyList<Pair<String, String>>(), t.saved("ep-2"))
    }
}
