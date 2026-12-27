package mihon.feature.sources

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.media.discover.AnimeIdentity
import mihon.feature.media.discover.AnimeLookup
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.runtime.InMemoryMediaSettingsStore
import mihon.feature.media.runtime.MediaOptions
import mihon.feature.media.runtime.MediaRepoEntry
import mihon.feature.media.runtime.MediaRepoFormat
import mihon.feature.media.runtime.MediaSourceHost
import mihon.feature.media.runtime.MediaTestSupport
import mihon.feature.sources.ShimFixtureSupport.read
import org.junit.jupiter.api.Test
import java.io.File

class SeanimeSearchMediaTest {

    private val named = CatalogMedia(id = 4242, idMal = 77, romaji = "Example Show", year = 2023, format = "TV")
    private val other = CatalogMedia(id = 1, romaji = "Example Show Specials")

    @Test
    fun `a search on its own takes the entry the words name, else AniList's first`(): Unit = runBlocking {
        suspend fun id(query: String, found: List<CatalogMedia>) =
            AnimeLookup.searchMedia(query) { found }?.get("id")?.jsonPrimitive?.int

        id("example show", listOf(other, named)) shouldBe 4242
        id("exam", listOf(other, named)) shouldBe 1
        id("exam", emptyList()) shouldBe null
        AnimeLookup.searchMedia("exam") { error("offline") } shouldBe null
    }

    @Test
    fun `a typed search and a match both hand the provider an AniList entry`(): Unit = runBlocking {
        MediaTestSupport.quickJsReady
        val dir = File(ShimFixtureSupport.fixtures, "seanime")
        val spec = ShimFixtureSupport.json(File(dir, "cases.json"))
        val source = spec["sources"]!!.jsonObject["by-id"]!!.jsonObject
        val asked = mutableListOf<String>()
        val host = MediaSourceHost.loadSeanime(
            prelude = MediaTestSupport.prelude,
            scripts = listOf(
                "novel-prelude.js" to read(File(ShimFixtureSupport.novelDist, "prelude.js")),
                "vendor.js" to read(File(ShimFixtureSupport.novelDist, "vendor.js")),
                "shim-base.js" to read(File(ShimFixtureSupport.shims, "common/shim-base.js")),
                "seanime-shim.js" to read(File(ShimFixtureSupport.shims, "seanime/seanime-shim.js")),
            ),
            entry = ShimFixtureSupport.entry("seanime", source, dir).toString(),
            code = read(File(dir, "by-id.js")),
            key = "seanime",
            id = 1,
            settings = InMemoryMediaSettingsStore(),
            environment = MediaTestSupport.environment(
                MediaTestSupport.client(ShimFixtureSupport.interceptor(spec, dir, mutableListOf())),
            ),
            searchMedia = { query ->
                asked += query
                AnimeLookup.searchMedia(query) { listOf(named) }
            },
        )
        host.use {
            it.search("example show").map { item -> item.title } shouldBe listOf("Example Show")
            val options = MediaOptions(extra = mapOf("media" to AnimeIdentity.from(named).mediaObject()))
            it.search("example show", options = options).size shouldBe 1
        }
        asked shouldBe listOf("example show")
    }

    @Test
    fun `only a Seanime id that is a link has a web page`() {
        fun entry(format: MediaRepoFormat) = MediaRepoEntry(
            repoUrl = "https://example.test/stream.json",
            key = "seanime",
            name = "Example",
            lang = "en",
            type = listOf("anime"),
            version = "1",
            scriptUrl = "",
            format = format,
        )

        entry(MediaRepoFormat.SEANIME).hasPage("ani:4242|mal:77|eps:12|aud:sub") shouldBe false
        entry(MediaRepoFormat.SEANIME).hasPage("https://stream.example.test/a/ex-show") shouldBe true
        entry(MediaRepoFormat.SORA).hasPage("ex-show") shouldBe true
    }
}
