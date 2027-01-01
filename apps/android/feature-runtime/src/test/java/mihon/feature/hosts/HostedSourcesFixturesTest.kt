package mihon.feature.hosts

import app.yorin.sourcehosts.HostedNovelSource
import app.yorin.sourcehosts.ireader.IReaderEnvironment
import app.yorin.sourcehosts.ireader.IReaderHost
import app.yorin.sourcehosts.kotatsu.KotatsuEnvironment
import app.yorin.sourcehosts.kotatsu.bridge.YorinKotatsuBridge
import app.yorin.sourcehosts.shosetsu.ShosetsuHost
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import java.io.File

/**
 * The fixtures of `contracts/fixtures/sources/{kotatsu,shosetsu,ireader}` run through the app's wiring: the hosted
 * sources as the manga list's [HostedCatalogueSource] and as Novels mode's [HostedNovelPlugin]. (:source-hosts runs
 * the same fixtures on the hosted models themselves.)
 */
class HostedSourcesFixturesTest {

    private val root = File(System.getProperty("yorin.sourcesFixtures")!!)

    private fun cases(format: String): JsonObject =
        Json.parseToJsonElement(
            File(root, "$format/${if (format == "ireader") "jvm-cases.json" else "cases.json"}").readText(),
        ).jsonObject

    private fun client(format: String, routes: JsonArray): OkHttpClient {
        val answers = routes.associate {
            val o = it.jsonObject
            o.getValue("url").jsonPrimitive.content to File(root, "$format/${o.getValue("file").jsonPrimitive.content}")
                .readText()
        }
        return OkHttpClient.Builder().addInterceptor(
            Interceptor { chain ->
                val request = chain.request()
                val body = answers[request.url.toString()]
                Response.Builder().request(request).protocol(Protocol.HTTP_1_1)
                    .code(if (body == null) 404 else 200).message(if (body == null) "Not Found" else "OK")
                    .body((body ?: "no route").toResponseBody("text/html; charset=utf-8".toMediaType()))
                    .build()
            },
        ).build()
    }

    private fun JsonObject.text(key: String) = getValue(key).jsonPrimitive.content

    @Test
    fun `a Kotatsu parser lists as a manga source with the fixture's results`() = runBlocking {
        val cases = cases("kotatsu")
        val http = client("kotatsu", cases.getValue("routes").jsonArray)
        val environment = KotatsuEnvironment(http, cases.getValue("environment").jsonObject.text("userAgent"))
        val result = YorinKotatsuBridge().create(
            environment,
            listOf("app.yorin.tests.kotatsu.ExampleComicsParser"),
            javaClass.classLoader,
        )
        result.notLoaded shouldBe emptyList()
        val source = HostedCatalogueSource(result.sources.single(), baseClient = { http })
        source.name shouldBe "Example Comics"
        source.lang shouldBe "en"
        source.supportsLatest shouldBe true

        val popular = source.getPopularManga(1)
        popular.mangas.map { it.url to it.title } shouldContainExactly listOf(
            "/manga/example-gate" to "The Example Gate",
            "/manga/sample-harbour" to "Sample Harbour",
        )
        popular.hasNextPage shouldBe true
        source.getPopularManga(2).hasNextPage shouldBe false
        source.getLatestUpdates(1).mangas.map { it.url } shouldContainExactly listOf("/manga/sample-harbour")
        source.getSearchManga(1, "  example gate ", FilterList()).mangas.map { it.title } shouldContainExactly
            listOf("The Example Gate")

        val manga = SManga.create().apply {
            url = "/manga/example-gate"
            title = "The Example Gate"
        }
        val update = source.getMangaUpdate(manga, emptyList(), fetchDetails = true, fetchChapters = true)
        update.manga.author shouldBe "A. Writer, B. Artist"
        update.manga.genre shouldBe "Fantasy, Mystery"
        update.manga.status shouldBe 1
        update.manga.initialized shouldBe true
        update.chapters.map { it.url to it.name } shouldContainExactly listOf(
            "/chapter/example-gate/2" to "Chapter 2",
            "/chapter/example-gate/1" to "The Road",
        )
        update.chapters.last().scanlator shouldBe "Example Group"

        val chapter = SChapter.create().apply {
            url = "/chapter/example-gate/2"
            name = "Chapter 2"
        }
        val pages = source.getPageList(chapter)
        pages.map { it.url } shouldContainExactly listOf("/view/example-gate/2/1", "/view/example-gate/2/2")
        source.getImageUrl(pages.first()) shouldBe "https://img.kotatsu.example.test/example-gate/2/1.webp"
    }

    private suspend fun checkNovelCases(format: String, source: HostedNovelSource) {
        val plugin = HostedNovelPlugin(source)
        for (case in cases(format).getValue("cases").jsonArray.map { it.jsonObject }) {
            val args = case.getValue("args").jsonObject
            // Cases that expect an error (a refused chapter type, no page two) are the hosted models' own, run in :source-hosts
            val expect = case["expect"] ?: continue
            when (case.text("call")) {
                "popular" -> plugin.popularNovels(args.getValue("page").jsonPrimitive.content.toInt())
                    .map { listOf(it.name, it.path, it.cover) } shouldBe expect.jsonArray.map {
                    val o = it.jsonObject
                    listOf(o.text("name"), o.text("path"), o["cover"]?.jsonPrimitive?.contentOrNullText())
                }
                "details" -> {
                    val novel = plugin.parseNovel(args.text("path"))
                    val want = expect.jsonObject
                    novel.name shouldBe want.text("name")
                    novel.status shouldBe want.text("status")
                    novel.chapters.orEmpty().map { it.path } shouldBe want.getValue("chapters").jsonArray
                        .map { it.jsonObject.text("path") }
                }
                "text" -> plugin.parseChapter(args.text("path")).replace(Regex(">\\s+<"), "><").trim() shouldBe
                    expect.jsonPrimitive.content.replace(Regex(">\\s+<"), "><").trim()
            }
        }
    }

    private fun kotlinx.serialization.json.JsonPrimitive.contentOrNullText(): String? =
        if (this is kotlinx.serialization.json.JsonNull) null else content

    @Test
    fun `a Shosetsu script lists under Novels with the fixture's results`() = runBlocking {
        val cases = cases("shosetsu")
        val http = client("shosetsu", cases.getValue("routes").jsonArray)
        val libraries = { name: String ->
            File(root, "shosetsu/repo/lib/$name.lua").takeIf { it.isFile }?.readText()
        }
        val script = File(root, "shosetsu/${cases.text("source")}").readText()
        val source = ShosetsuHost.load(script, http, libraries).source!!
        checkNovelCases("shosetsu", source)
    }

    @Test
    fun `an IReader extension lists under Novels with the fixture's results`() = runBlocking {
        val cases = cases("ireader")
        val http = client("ireader", cases.getValue("routes").jsonArray)
        val result = IReaderHost.load(
            javaClass.classLoader,
            listOf("app.yorin.tests.ireader.ExampleIReaderNovels", "app.yorin.tests.ireader.Missing"),
            IReaderEnvironment(http),
        )
        result.notLoaded.map { it.name } shouldBe listOf("Missing")
        checkNovelCases("ireader", result.sources.single())
    }

    @Test
    fun `hosted novel sources become installed records that keep their own id`() {
        val http = client("shosetsu", cases("shosetsu").getValue("routes").jsonArray)
        val script = File(root, "shosetsu/${cases("shosetsu").text("source")}").readText()
        val sources = HostedNovelSources()
        val libraries = { name: String -> File(root, "shosetsu/repo/lib/$name.lua").takeIf { it.isFile }?.readText() }
        val loaded = ShosetsuHost.load(script, http, libraries).source!!
        sources.update(
            "shosetsu",
            listOf(
                HostedNovelSources.Entry(
                    "shosetsu",
                    "970001",
                    HostedNovelPlugin(loaded),
                    "1.2.0",
                    "https://x.test/index.json",
                ),
            ),
        )
        val record = sources.records().single()
        record.ownSourceId shouldBe loaded.info.id
        record.sourceId shouldBe loaded.info.id
        record.pluginId shouldBe "shosetsu.${loaded.info.id}"
        sources.plugin(loaded.info.id) shouldBe sources.entry(loaded.info.id)!!.plugin
    }

    @Test
    fun `a legacy id reaches its source and moves unless an installed source owns it`() {
        val old = 5311770000000000001L
        val source = IReaderHost.load(
            javaClass.classLoader,
            listOf("app.yorin.tests.ireader.ExampleIReaderNovels"),
            IReaderEnvironment(OkHttpClient()),
        ).sources.single()
        val plugin = HostedNovelPlugin(source)
        val sources = HostedNovelSources()
        val entry = HostedNovelSources.Entry("ireader", "one", plugin, "1", "https://x.test/index.min.json")
        sources.update("ireader", listOf(entry, entry))

        sources.records().map { it.sourceId } shouldBe listOf(source.info.id)
        sources.plugin(old) shouldBe plugin
        legacyNovelIdMoves(listOf(plugin), emptySet()) shouldBe mapOf(old to source.info.id)
        legacyNovelIdMoves(listOf(plugin), setOf(old)) shouldBe emptyMap()
    }
}
