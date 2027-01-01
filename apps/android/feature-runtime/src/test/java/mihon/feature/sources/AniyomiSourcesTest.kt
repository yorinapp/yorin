package mihon.feature.sources

import io.kotest.matchers.shouldBe
import mihon.feature.media.aniyomi.AniyomiExtension
import mihon.feature.sources.browse.BrowseSourcesPlanner
import org.junit.jupiter.api.Test

class AniyomiSourcesTest {

    private fun listing(pkg: String, store: String, code: Long = 1, lib: Double = 14.0, lang: String = "en") =
        AniyomiExtension.Available(
            name = "Aniyomi: $pkg",
            pkgName = pkg,
            versionName = "14.$code",
            versionCode = code,
            libVersion = lib,
            lang = lang,
            isNsfw = false,
            apkUrl = "$store/$pkg.apk",
            iconUrl = "",
            sources = emptyList(),
            storeUrl = store,
            storeName = store,
            signingKey = "key",
        )

    private fun installed(pkg: String, code: Long) = AniyomiExtension.Installed(
        name = "Aniyomi: $pkg",
        pkgName = pkg,
        versionName = "14.$code",
        versionCode = code,
        libVersion = 14.0,
        lang = "en",
        isNsfw = false,
        sources = emptyList(),
        signatures = emptyList(),
    )

    @Test
    fun `aniyomi extensions fill the anime Get more cards next to the other repositories`() {
        val offered = AniyomiSources.offered(
            listOf(listing("a", "https://x/index.min.json"), listing("b", "https://x/index.min.json")),
            present = setOf("b"),
        )
        offered.map { it.kind }.toSet() shouldBe setOf(SourceKind.ANIME)
        offered.map { it.installed } shouldBe listOf(false, true)
        offered.all { it.origin is SourceOrigin.Aniyomi } shouldBe true
        val cards = BrowseSourcesPlanner.getMore(offered, SourceKind.ANIME, listOf("en"))
        cards.map { it.repoUrl } shouldBe listOf("https://x/index.min.json")
        cards[0].shown.map { it.name } shouldBe listOf("a")
        BrowseSourcesPlanner.getMore(offered, SourceKind.MANGA, listOf("en")) shouldBe emptyList()
    }

    @Test
    fun `an unsupported library version is listed but cannot run`() {
        val offered = AniyomiSources.offered(listOf(listing("old", "https://x/i", lib = 1.0)), emptySet())
        offered.single().runnable shouldBe false
        BrowseSourcesPlanner.getMore(offered, SourceKind.ANIME, listOf("en")) shouldBe emptyList()
    }

    @Test
    fun `an update is a newer supported listing of an installed extension`() {
        val listings = listOf(listing("a", "https://x/i", code = 3), listing("b", "https://x/i", code = 1))
        val updates = AniyomiSources.updates(listings, listOf(installed("a", 2), installed("b", 1)))
        updates.map { it.rowKey } shouldBe listOf("aniyomi-ext:a")
    }
}
