package mihon.feature.media.switcher

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class WatchSourceKindTest {
    @Test
    fun `every kind from its choice key`() {
        WatchSourceKind.forChoiceKey("addons") shouldBe WatchSourceKind.STREMIO
        WatchSourceKind.forChoiceKey("addon:abc") shouldBe WatchSourceKind.CLOUDSTREAM
        WatchSourceKind.forChoiceKey("source:7", isAniyomi = true) shouldBe WatchSourceKind.ANIYOMI
        WatchSourceKind.forChoiceKey("source:7") shouldBe WatchSourceKind.EXTENSION
        WatchSourceKind.forChoiceKey("other") shouldBe null
    }

    @Test
    fun `a choice takes its kind from its key`() {
        WatchChoice(WatchChoice.addon("k"), "AnimeUnity").kind shouldBe WatchSourceKind.CLOUDSTREAM
        WatchChoice(WatchChoice.ADDONS, "Stremio add-ons").kind shouldBe WatchSourceKind.STREMIO
    }

    @Test
    fun `spoken reads the kind after the name`() {
        WatchSourceKind.spoken("AnimeUnity", "CloudStream") shouldBe "AnimeUnity, CloudStream"
        WatchSourceKind.spoken("All sources", null) shouldBe "All sources"
    }

    @Test
    fun `a blank icon falls back to the kind icon`() {
        WatchSourceKind.iconModel(null) shouldBe null
        WatchSourceKind.iconModel("  ") shouldBe null
        WatchSourceKind.iconModel("https://example.com/i.png") shouldBe "https://example.com/i.png"
    }
}
