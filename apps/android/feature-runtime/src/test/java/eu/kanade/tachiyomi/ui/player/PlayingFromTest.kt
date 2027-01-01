package eu.kanade.tachiyomi.ui.player

import io.kotest.matchers.shouldBe
import mihon.feature.media.switcher.WatchSourceKind
import org.junit.jupiter.api.Test

class PlayingFromTest {
    private val choices = listOf(
        SourceChoice("addons", "Stremio add-ons", WatchSourceKind.STREMIO),
        SourceChoice("addon:a", "AnimeUnity", WatchSourceKind.CLOUDSTREAM, "https://example.com/a.png"),
        SourceChoice("source:7", "Gogo", WatchSourceKind.EXTENSION),
    )

    @Test
    fun `a stream's provider resolves to its choice`() {
        PlayingFrom.resolve("animeunity", choices)?.kind shouldBe WatchSourceKind.CLOUDSTREAM
        PlayingFrom.resolve("Gogo", choices)?.key shouldBe "source:7"
    }

    @Test
    fun `an unlisted provider is a Stremio add-on when they are listed`() {
        PlayingFrom.resolve("Torrentio", choices)?.name shouldBe "Torrentio"
        PlayingFrom.resolve("Torrentio", choices)?.kind shouldBe WatchSourceKind.STREMIO
        PlayingFrom.resolve("Torrentio", choices.drop(1)) shouldBe null
    }

    @Test
    fun `a Stremio add-on takes its manifest logo`() {
        val logos = mapOf("Torrentio" to "https://example.com/t.png")
        PlayingFrom.resolve("Torrentio", choices, logos)?.icon shouldBe "https://example.com/t.png"
        PlayingFrom.resolve("Other", choices, logos)?.icon shouldBe null
    }

    @Test
    fun `no provider shows nothing`() {
        PlayingFrom.resolve(null, choices) shouldBe null
        PlayingFrom.resolve("  ", choices) shouldBe null
        WatchSourceKind.line("AnimeUnity", "CloudStream") shouldBe "AnimeUnity · CloudStream"
    }
}
