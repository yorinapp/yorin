package mihon.feature.novels.tsundoku

import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

/**
 * `contracts/fixtures/sources/tsundoku`: the loader's routing of `isNovelSource` sources and what a chapter's text
 * becomes. The example extension is described, not built, so its sources are written here after it.
 */
class TsundokuRoutingTest {

    private val dir = File(System.getProperty("yorin.sourcesFixtures")!!, "tsundoku")
    private val cases = Json.parseToJsonElement(File(dir, "cases.json").readText()).jsonObject
    private val extension = Json.parseToJsonElement(File(dir, "example-extension.json").readText()).jsonObject

    private abstract class FakeSource(override val id: Long, override val name: String) : Source {
        override val lang = "en"
        override val supportsLatest = false
        override suspend fun getPopularManga(page: Int) = MangasPage(emptyList(), false)
        override suspend fun getLatestUpdates(page: Int) = MangasPage(emptyList(), false)
        override suspend fun getSearchManga(page: Int, query: String, filters: FilterList) =
            MangasPage(emptyList(), false)
        override suspend fun getMangaUpdate(
            manga: SManga,
            chapters: List<SChapter>,
            fetchDetails: Boolean,
            fetchChapters: Boolean,
        ) = SMangaUpdate(manga, chapters)
        override suspend fun getPageList(chapter: SChapter): List<Page> = emptyList()
    }

    private val texts: Map<String, String> = extension["sources"]!!.jsonArray
        .map { it.jsonObject }.firstNotNullOf { it["pageText"]?.jsonObject }
        .mapValues { (_, file) -> File(dir, file.jsonPrimitive.content).readText() }

    /** Kotlin `val isNovelSource` and a suspending `fetchPageText`, as a Kotlin extension compiles. */
    private inner class ExampleNovels : FakeSource(4718291300457123401, "Example Novels") {
        val isNovelSource = true
        suspend fun fetchPageText(page: Page): String = texts.getValue(page.url)
        override suspend fun getPageList(chapter: SChapter) =
            listOf(
                Page(0, "https://novels.example.test${chapter.url}" + if (chapter.url.endsWith("/2")) ".txt" else ""),
            )
    }

    private class ExampleComics : FakeSource(4718291300457123402, "Example Comics") {
        val isNovelSource = false
        suspend fun fetchPageText(page: Page): String = "ignored"
    }

    private class ExamplePlain : FakeSource(4718291300457123403, "Example Plain")

    private class ExampleBroken : FakeSource(4718291300457123404, "Example Broken") {
        val isNovelSource = true
    }

    /** Java-style: `isNovelSource()` getter and a blocking `fetchPageText(Page)`. */
    private class JavaStyle : FakeSource(7, "Java style") {
        fun isNovelSource() = true
        fun fetchPageText(page: Page): String = "From Java"
    }

    private fun sources(): Map<String, Source> = listOf(
        ExampleNovels(),
        ExampleComics(),
        ExamplePlain(),
        ExampleBroken(),
    )
        .associateBy { it.name.replace(" ", "") }

    @Test
    fun `loader cases route sources as the fixture says`() {
        val all = sources()
        val split = TsundokuRouting.split(all.values.toList())
        for (case in cases["loaderCases"]!!.jsonArray.map { it.jsonObject }) {
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.jsonPrimitive.content) {
                val name = case["source"]!!.jsonPrimitive.content
                if (name == "*") {
                    split.novels.size shouldBe expect["novelSources"]!!.jsonPrimitive.content.toInt()
                    split.manga.size shouldBe expect["mangaSources"]!!.jsonPrimitive.content.toInt()
                    split.notLoaded.size shouldBe expect["notLoaded"]!!.jsonPrimitive.content.toInt()
                    all.values.map { it.lang }.toSet() shouldBe setOf(expect["lang"]!!.jsonPrimitive.content)
                } else {
                    val source = all.getValue(name.removePrefix("Example").let { "Example$it" })
                    expect["sourceId"]?.let { source.id.toString() shouldBe it.jsonPrimitive.content }
                    val route = TsundokuRouting.route(source)
                    when (expect["route"]!!.jsonPrimitive.content) {
                        "novels" -> route.shouldBeInstanceOf<TsundokuRoute.Novels>()
                        "manga" -> route shouldBe TsundokuRoute.Manga
                        "notLoaded" -> {
                            route.shouldBeInstanceOf<TsundokuRoute.NotLoaded>()
                            (route as TsundokuRoute.NotLoaded).reason shouldBe expect["reason"]!!.jsonPrimitive.content
                        }
                    }
                }
            }
        }
    }

    @Test
    fun `the getter and a blocking fetchPageText of a Java-style source are found`(): Unit = runBlocking {
        val route = TsundokuRouting.route(JavaStyle())
        route.shouldBeInstanceOf<TsundokuRoute.Novels>()
        (route as TsundokuRoute.Novels).reader.read(Page(0, "x")) shouldBe "From Java"
    }

    @Test
    fun `page cases give the text a chapter's pages read`(): Unit = runBlocking {
        val novels = ExampleNovels()
        val reader = (TsundokuRouting.route(novels) as TsundokuRoute.Novels).reader
        val plugin = TsundokuNovelPlugin(novels, reader, "https://novels.example.test")
        plugin.sourceId shouldBe 4718291300457123401
        for (case in cases["pageCases"]!!.jsonArray.map { it.jsonObject }) {
            withClue(case["name"]!!.jsonPrimitive.content) {
                val html = plugin.parseChapter(case["chapter"]!!.jsonPrimitive.content)
                val blocks = case["expect"]!!.jsonObject["blocks"]!!.jsonArray.map { it.jsonObject }
                // Plain text becomes one <p> per paragraph; HTML goes on to the reader's block rules as it is
                val folded = html.replace(Regex("\\s+"), " ")
                val paragraphs = Regex("<p>(.*?)</p>").findAll(folded).map { it.groupValues[1] }.toList()
                blocks.filter { it["tag"]!!.jsonPrimitive.content == "p" }.forEach { block ->
                    val text = block["text"]!!.jsonPrimitive.content
                    (paragraphs.any { it == text } || text in folded) shouldBe true
                }
            }
        }
        // plain text, exactly: one p per blank-line block
        plugin.parseChapter("/novel/example-gate/2") shouldBe
            "<p>Plain text chapter, first line.</p>\n<p>Second paragraph after a blank line.</p>"
    }

    @Test
    fun `plain text is escaped and HTML is left alone`() {
        TsundokuRouting.toHtml("a < b & c\n\n\nnext") shouldBe "<p>a &lt; b &amp; c</p>\n<p>next</p>"
        TsundokuRouting.toHtml("<h2>Title</h2><p>Text</p>") shouldBe "<h2>Title</h2><p>Text</p>"
        TsundokuRouting.toHtml("  \n<p>x</p>") shouldBe "  \n<p>x</p>"
        TsundokuRouting.toHtml("") shouldBe ""
    }
}
