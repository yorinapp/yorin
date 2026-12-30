package app.yorin.yorin_extensions.host

import app.yorin.yorin_extensions.testext.TestSite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldStartWith
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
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

class ExtensionHostTest {

    private class FakeRegistry(val extensions: List<LoadedExtension>) : ExtensionRegistry {
        override fun installed() = extensions
        override fun install(args: JsonObject) = throw HostException("unsupported", "not in tests")
        override fun uninstall(pkgName: String) = throw HostException("notInstalled", pkgName)
        override fun repo(url: String): JsonElement = throw HostException("unsupported", "not in tests")
    }

    @TempDir
    lateinit var cache: File

    private lateinit var host: ExtensionHost

    @BeforeEach
    fun setUp() {
        TestSite.requests.clear()
        TestSite.failNext = false
        // Loaded by name, relative to the package, as the host loads an APK's `tachiyomi.extension.class`.
        val sources = SourceClasses.instantiate("app.yorin.yorin_extensions", ".testext.TestSourceFactory", javaClass.classLoader!!)
        val extension = LoadedExtension(
            pkgName = "app.yorin.yorin_extensions.testext",
            name = "Tachiyomi: Example",
            versionName = "1.4.1",
            versionCode = 1,
            libVersion = 1.4,
            contentWarning = "SAFE",
            signatures = listOf("abc"),
            sources = sources,
        )
        host = ExtensionHost(FakeRegistry(listOf(extension)), ImageFiles(cache))
    }

    private fun call(method: String, args: String = "{}"): JsonElement {
        val answer = Json.parseToJsonElement(host.call(method, args)).jsonObject
        answer["error"]?.let { throw AssertionError("$method failed: $it") }
        return answer.getValue("result")
    }

    private fun error(method: String, args: String = "{}"): Pair<String, String> {
        val error = Json.parseToJsonElement(host.call(method, args)).jsonObject.getValue("error").jsonObject
        return error.getValue("code").jsonPrimitive.content to error.getValue("message").jsonPrimitive.content
    }

    /** contracts/fixtures/extension-host/source-ids.json: "Example Source", en, versionId 1. */
    private val en = "6628183722287643656"

    @Test
    fun `sources are listed with string ids, headers and the extension`() {
        val sources = call("sources").jsonArray
        sources.size shouldBe 2
        val first = sources[0].jsonObject
        first.getValue("id").jsonPrimitive.content shouldBe en
        first.getValue("lang").jsonPrimitive.content shouldBe "en"
        first.getValue("supportsLatest").jsonPrimitive.boolean shouldBe true
        first.getValue("pkgName").jsonPrimitive.content shouldBe "app.yorin.yorin_extensions.testext"
        first.getValue("family").jsonPrimitive.content shouldBe "manga"
        first.getValue("configurable").jsonPrimitive.boolean shouldBe false
        first.getValue("baseUrl").jsonPrimitive.content shouldBe TestSite.BASE
        first.getValue("headers").jsonObject.getValue("Referer").jsonPrimitive.content shouldBe "${TestSite.BASE}/"

        val installed = call("installed").jsonArray.single().jsonObject
        installed.getValue("lang").jsonPrimitive.content shouldBe "all"
        installed.getValue("libVersion").jsonPrimitive.content shouldBe "1.4"
        (installed.getValue("sources") as JsonArray).size shouldBe 2
    }

    @Test
    fun `popular, details, chapters and pages go through the extension`() {
        val page = call("popular", """{"source":"$en","page":1}""").jsonObject
        page.getValue("hasNextPage").jsonPrimitive.boolean shouldBe true
        val manga = page.getValue("mangas").jsonArray.single().jsonObject
        manga.getValue("url").jsonPrimitive.content shouldBe "/manga/1"
        manga.getValue("title").jsonPrimitive.content shouldBe "One"
        manga.getValue("thumbnailUrl").jsonPrimitive.content shouldBe "${TestSite.BASE}/cover/1.jpg"
        TestSite.requests.last().header("Referer") shouldBe "${TestSite.BASE}/"

        val details = call("details", """{"source":"$en","manga":{"url":"/manga/1","title":"One"}}""").jsonObject
        details.getValue("url").jsonPrimitive.content shouldBe "/manga/1"
        details.getValue("title").jsonPrimitive.content shouldBe "One"
        details.getValue("author").jsonPrimitive.content shouldBe "Someone"
        details.getValue("status").jsonPrimitive.content shouldBe "2"
        details.getValue("updateStrategy").jsonPrimitive.content shouldBe "ALWAYS_UPDATE"

        val chapters = call("chapters", """{"source":"$en","manga":{"url":"/manga/1","title":"One"}}""").jsonArray
        chapters.map { it.jsonObject.getValue("name").jsonPrimitive.content } shouldBe listOf("Chapter 2", "Chapter 1")
        chapters[0].jsonObject.getValue("chapterNumber").jsonPrimitive.content shouldBe "2.0"
        chapters[0].jsonObject.getValue("dateUpload").jsonPrimitive.content shouldBe "1700000000000"

        val pages = call("pages", """{"source":"$en","chapter":{"url":"/chapter/2","name":"Chapter 2"}}""").jsonArray
        pages.map { it.jsonObject.getValue("index").jsonPrimitive.content } shouldBe listOf("0", "1")
        pages[1].jsonObject.getValue("imageUrl").jsonPrimitive.content shouldBe "${TestSite.BASE}/img/1.png"
    }

    @Test
    fun `an image is downloaded through the source's client into a file once`() {
        val args = """{"source":"$en","page":{"index":0,"url":"","imageUrl":"${TestSite.BASE}/img/0.png"}}"""
        val image = call("image", args).jsonObject
        image.getValue("contentType").jsonPrimitive.content shouldBe "image/png"
        val file = File(image.getValue("path").jsonPrimitive.content)
        file.readBytes().toList() shouldBe TestSite.PNG.toList()
        file.parentFile shouldBe cache
        TestSite.requests.last().header("Referer") shouldBe "${TestSite.BASE}/"

        val count = TestSite.requests.size
        call("image", args).jsonObject.getValue("path").jsonPrimitive.content shouldBe file.absolutePath
        TestSite.requests.size shouldBe count
    }

    @Test
    fun `filters are listed and search takes them back`() {
        val filters = call("filters", """{"source":"$en"}""").jsonArray
        filters.map { it.jsonObject.getValue("type").jsonPrimitive.content } shouldBe listOf("header", "text")
        val state = """[{"type":"header"},{"type":"text","state":"Ann"}]"""
        val found = call("search", """{"source":"$en","page":1,"query":"moon","filters":$state}""").jsonObject
        found.getValue("mangas").jsonArray.single().jsonObject.getValue("title").jsonPrimitive.content shouldBe "One moon Ann"
    }

    @Test
    fun `refusals answer the protocol's error codes`() {
        val fr = call("sources").jsonArray[1].jsonObject.getValue("id").jsonPrimitive.content
        error("latest", """{"source":"$fr","page":1}""").first shouldBe "unsupported"
        error("popular", """{"source":"1","page":1}""") shouldBe ("unknownSource" to "no source 1")
        error("popular", """{"page":1}""").first shouldBe "badRequest"
        error("details", """{"source":"$en"}""") shouldBe ("badRequest" to "missing manga")
        error("popular", "[1]").first shouldBe "badRequest"
        error("nothing").first shouldBe "unknownMethod"
        error("preferences", """{"source":"$en"}""").first shouldBe "unsupported"
        TestSite.failNext = true
        error("popular", """{"source":"$en","page":1}""") shouldBe ("http" to "HTTP 500")
    }

    @Test
    fun `a manga's memo goes back to the extension`() {
        val manga = HostJson.mangaFrom(Json.parseToJsonElement("""{"url":"/m","title":"T","memo":{"a":1}}""").jsonObject)
        HostJson.manga(manga).getValue("memo").toString() shouldBe """{"a":1}"""
        HostJson.manga(manga).getValue("initialized").jsonPrimitive.boolean shouldBe false
        HostJson.error("x", null) shouldStartWith """{"error":{"code":"x""""
    }
}
