package app.yorin.yorin_extensions.host

import app.yorin.yorin_extensions.testext.TestAnimeSite
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

class AnimeHostTest {

    private class FakeRegistry(val extensions: List<LoadedExtension>) : ExtensionRegistry {
        override fun installed() = extensions
        override fun install(args: JsonObject) = throw HostException("unsupported", "not in tests")
        override fun uninstall(pkgName: String) = throw HostException("notInstalled", pkgName)
        override fun repo(url: String): JsonElement = throw HostException("unsupported", "not in tests")
    }

    @TempDir
    lateinit var cache: File

    private lateinit var host: ExtensionHost
    private lateinit var id: String

    @BeforeEach
    fun setUp() {
        TestAnimeSite.requests.clear()
        TestAnimeSite.failNext = false
        val sources = SourceClasses.instantiateAnime(
            "app.yorin.yorin_extensions",
            ".testext.TestAnimeSourceFactory",
            javaClass.classLoader!!,
        )
        val extension = LoadedExtension(
            pkgName = "app.yorin.yorin_extensions.testanime",
            name = "Aniyomi: Example",
            versionName = "16.1",
            versionCode = 1,
            libVersion = 16.0,
            contentWarning = "SAFE",
            signatures = listOf("abc"),
            sources = emptyList(),
            family = "anime",
            animeSources = sources,
        )
        host = ExtensionHost(FakeRegistry(listOf(extension)), ImageFiles(cache))
        id = sources.single().id.toString()
    }

    private fun call(method: String, args: String = "{}"): JsonElement {
        val answer = Json.parseToJsonElement(host.call(method, args)).jsonObject
        answer["error"]?.let { throw AssertionError("$method failed: $it") }
        return answer.getValue("result")
    }

    private fun error(method: String, args: String = "{}"): String =
        Json.parseToJsonElement(host.call(method, args)).jsonObject.getValue("error").jsonObject
            .getValue("code").jsonPrimitive.content

    private fun JsonObject.text(key: String) = getValue(key).jsonPrimitive.content

    @Test
    fun `anime sources are listed with the anime family`() {
        val source = call("sources").jsonArray.single().jsonObject
        source.text("id") shouldBe id
        source.text("family") shouldBe "anime"
        source.text("name") shouldBe "Example Anime"
        source.text("baseUrl") shouldBe TestAnimeSite.BASE
        source.getValue("supportsLatest").jsonPrimitive.boolean shouldBe true
        source.getValue("configurable").jsonPrimitive.boolean shouldBe false
        val installed = call("installed").jsonArray.single().jsonObject
        installed.text("family") shouldBe "anime"
        installed.text("lang") shouldBe "en"
        installed.getValue("sources").jsonArray.single().jsonObject.text("family") shouldBe "anime"
    }

    @Test
    fun `popular, latest and search answer animes`() {
        val popular = call("anime.popular", """{"source":"$id","page":1}""").jsonObject
        popular.getValue("hasNextPage").jsonPrimitive.boolean shouldBe true
        val anime = popular.getValue("animes").jsonArray.single().jsonObject
        anime.text("url") shouldBe "/anime/1"
        anime.text("title") shouldBe "One"
        anime.text("thumbnailUrl") shouldBe "${TestAnimeSite.BASE}/cover/1.jpg"
        TestAnimeSite.requests.last().header("Referer") shouldBe "${TestAnimeSite.BASE}/"

        call("anime.latest", """{"source":"$id","page":2}""").jsonObject.getValue("animes").jsonArray.size shouldBe 1
        TestAnimeSite.requests.last().url.queryParameter("page") shouldBe "2"

        val state = """[{"type":"header"},{"type":"text","state":"Ghibli"}]"""
        val found = call("anime.search", """{"source":"$id","page":1,"query":"moon","filters":$state}""").jsonObject
        found.getValue("animes").jsonArray.single().jsonObject.text("title") shouldBe "One moon Ghibli"

        val filters = call("anime.filters", """{"source":"$id"}""").jsonArray
        filters.map { it.jsonObject.text("type") } shouldBe listOf("header", "text")
    }

    @Test
    fun `details, episodes and videos go through the extension`() {
        val details = call("anime.details", """{"source":"$id","anime":{"url":"/anime/1","title":"One"}}""").jsonObject
        details.text("url") shouldBe "/anime/1"
        details.text("title") shouldBe "One"
        details.text("author") shouldBe "Studio X"
        details.text("description") shouldBe "About one."
        details.text("genre") shouldBe "Action, Drama"
        details.text("status") shouldBe "2"

        val episodes = call("anime.episodes", """{"source":"$id","anime":$details}""").jsonArray
        episodes.map { it.jsonObject.text("name") } shouldBe listOf("Episode 2", "Episode 1")
        episodes[0].jsonObject.text("episodeNumber") shouldBe "2.0"
        episodes[0].jsonObject.text("dateUpload") shouldBe "1700000000000"

        // Hoster Beta fails and is left out; Alpha's two videos come back resolved.
        val videos = call("anime.videos", """{"source":"$id","episode":{"url":"/episode/2","name":"Episode 2"}}""").jsonArray
        videos.map { it.jsonObject.text("url") } shouldBe
            listOf("${TestAnimeSite.BASE}/v/a720.m3u8", "${TestAnimeSite.BASE}/v/a1080.m3u8")
        val first = videos[0].jsonObject
        first.text("quality") shouldBe "720p"
        first.text("hoster") shouldBe "Alpha"
        first.getValue("headers").jsonObject.text("Referer") shouldBe "${TestAnimeSite.BASE}/embed"
        first.getValue("subtitleTracks").jsonArray.single().jsonObject.text("lang") shouldBe "English"
        val stamp = first.getValue("timestamps").jsonArray.single().jsonObject
        stamp.text("type") shouldBe "Opening"
        stamp.text("end") shouldBe "90.0"
    }

    @Test
    fun `refusals answer the protocol's error codes`() {
        error("anime.popular", """{"source":"1","page":1}""") shouldBe "unknownSource"
        error("anime.popular", """{"page":1}""") shouldBe "badRequest"
        error("anime.details", """{"source":"$id"}""") shouldBe "badRequest"
        error("anime.nothing") shouldBe "unknownMethod"
        error("anime.preferences", """{"source":"$id"}""") shouldBe "unsupported"
        TestAnimeSite.failNext = true
        error("anime.popular", """{"source":"$id","page":1}""") shouldBe "http"
    }
}
