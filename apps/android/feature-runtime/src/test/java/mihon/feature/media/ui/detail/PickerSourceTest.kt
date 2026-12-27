package mihon.feature.media.ui.detail

import io.kotest.matchers.shouldBe
import mihon.feature.media.switcher.WatchChoice
import mihon.feature.media.switcher.WatchSourceKind
import org.junit.jupiter.api.Test

class PickerSourceTest {
    private val choices = listOf(
        WatchChoice(WatchChoice.addon("k"), "AnimeUnity", icon = "https://x/icon.png"),
        WatchChoice(WatchChoice.ADDONS, "Stremio add-ons"),
    )

    @Test
    fun `a switchable source keeps its icon and kind`() {
        val s = PickerSource.of("animeunity", choices, emptyMap())
        s?.kind shouldBe WatchSourceKind.CLOUDSTREAM
        s?.icon shouldBe "https://x/icon.png"
    }

    @Test
    fun `an add-on takes its logo and the Stremio kind`() {
        val s = PickerSource.of("Torrentio", choices, mapOf("Torrentio" to "https://x/logo.png"))
        s?.kind shouldBe WatchSourceKind.STREMIO
        s?.icon shouldBe "https://x/logo.png"
    }

    @Test
    fun `an add-on is found even when the title lists no choices`() {
        PickerSource.of("Torrentio", emptyList(), mapOf("Torrentio" to null))?.kind shouldBe WatchSourceKind.STREMIO
    }

    @Test
    fun `an unknown group has neither`() {
        PickerSource.of("Server 1", choices.take(1), emptyMap()) shouldBe null
    }
}
