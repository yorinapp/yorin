package mihon.feature.sources

import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.seanime.SeanimeMarketplace
import org.junit.jupiter.api.Test

class SeanimeMarketplaceTest {

    private val address = "https://example.test/market/marketplace.json"

    private fun row(id: String, type: String, language: String = "javascript") =
        """{"id":"$id","type":"$type","language":"$language","lang":"it","manifestURI":"demo/$id-$type.json"}"""

    private val listings = SeanimeMarketplace.read(
        address,
        listOf(
            row("demo", "manga-provider"),
            row("demo", "onlinestream-provider"),
            row("demo-torrent", "anime-torrent-provider"),
            row("demo-ts", "onlinestream-provider", "typescript"),
            row("demo-go", "onlinestream-provider", "go"),
            row("demo-plugin", "plugin"),
            row("demo-custom", "custom-source"),
        ).joinToString(",", "[", "]"),
    )!!

    @Test
    fun `one manifest is not a marketplace`() {
        SeanimeMarketplace.read(address, row("demo", "manga-provider")).shouldBeNull()
    }

    @Test
    fun `rows keep the content language and their own manifest address`() {
        listings.map { it.lang }.distinct() shouldBe listOf("it")
        listings.first().manifestUrl shouldBe "https://example.test/market/demo/demo-manga-provider.json"
    }

    @Test
    fun `get more offers what runs here under manga or anime`() {
        val offered = seanimeOffered(listings, emptySet())

        offered.map { it.name to it.kind } shouldBe listOf(
            "demo" to SourceKind.MANGA,
            "demo" to SourceKind.ANIME,
            "demo-torrent" to SourceKind.ANIME,
            "demo-ts" to SourceKind.ANIME,
        )
        offered.all { it.repoUrl == address } shouldBe true
    }

    @Test
    fun `typescript runs and go is refused in words`() {
        listings.single { it.id == "demo-ts" }.unsupported.shouldBeNull()
        listings.single { it.id == "demo-go" }.unsupported shouldBe
            "Seanime extensions written in Go are not supported in Yorin"
    }

    @Test
    fun `each kind installs into its own place`() {
        listings.take(3).map { it.ref::class } shouldBe listOf(
            ManagedRef.JsExtension::class,
            ManagedRef.MediaSource::class,
            ManagedRef.HayaseSource::class,
        )
        val installed = setOf(listings[1].ref.key)

        seanimeOffered(listings, installed).map { it.installed } shouldBe listOf(false, true, false, false)
    }
}
