package mihon.feature.sources

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import shiori.domain.media.model.MediaSources

class SourceChoicesTest {

    @Test
    fun `pin and unpin share the manga store keys by decimal id`() {
        val media = MediaSources.sourceId("lnreader|example")
        val pinned = SourceChoices.togglePinned(setOf("5"), media)
        pinned shouldBe setOf("5", media.toString())
        SourceChoices.togglePinned(pinned, media) shouldBe setOf("5")
    }

    @Test
    fun `hide and show change only the given ids`() {
        val hidden = SourceChoices.hidden(setOf("1"), listOf(2L, 3L), hide = true)
        hidden shouldBe setOf("1", "2", "3")
        SourceChoices.hidden(hidden, listOf(2L, 3L), hide = false) shouldBe setOf("1")
        SourceChoices.toggleHidden(setOf("1"), 1L) shouldBe emptySet()
    }

    @Test
    fun `old novel hidden set merges into the shared one`() {
        SourceChoices.withLegacyNovelHidden(setOf("1", "2"), setOf("2", "9")) shouldBe setOf("1", "2", "9")
        SourceChoices.withLegacyNovelHidden(setOf("1"), emptySet()) shouldBe setOf("1")
    }

    @Test
    fun `add-on ids are stable and distinct per add-on`() {
        SourceChoices.addonId("https://a.example/manifest.json") shouldBe
            SourceChoices.addonId("https://a.example/manifest.json")
        (SourceChoices.addonId("a") != SourceChoices.addonId("b")) shouldBe true
        (SourceChoices.addonId("a") != MediaSources.STREMIO_ID) shouldBe true
    }

    @Test
    fun `setup row kind follows which list holds the id`() {
        val manga = setOf("1")
        val media = setOf("2")
        val novel = setOf("3")
        SourceChoices.kindOf("1", manga, media, novel) shouldBe "manga"
        SourceChoices.kindOf("2", manga, media, novel) shouldBe "media"
        SourceChoices.kindOf("3", manga, media, novel) shouldBe "novel"
        SourceChoices.kindOf("4", manga, media, novel) shouldBe null
    }
}
