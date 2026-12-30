package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.delay
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

/**
 * `contracts/fixtures/sources/tsundoku/cases.json`: what the host does with the sources of a Tsundoku-style extension
 * (`example-extension.json`: described, not built), here as four small sources with the members it lists. Page text
 * comes from the fixture's `pages/`.
 */
class TsundokuTest {
    private val dir = File(System.getProperty("yorin.sourcesFixtures") ?: "../../../../contracts/fixtures/sources/tsundoku")
    private val cases = Json.parseToJsonElement(File(dir, "cases.json").readText()).jsonObject
    private val extension = Json.parseToJsonElement(File(dir, "example-extension.json").readText()).jsonObject

    private abstract class Base(override val id: Long, override val name: String) : Source {
        override val supportsLatest = false
        override suspend fun getPopularManga(page: Int) = MangasPage(emptyList(), false)
        override suspend fun getLatestUpdates(page: Int) = MangasPage(emptyList(), false)
        override suspend fun getSearchManga(page: Int, query: String, filters: FilterList) = MangasPage(emptyList(), false)
        override fun getFilterList() = FilterList()
        override suspend fun getMangaUpdate(manga: SManga, chapters: List<SChapter>, fetchDetails: Boolean, fetchChapters: Boolean) =
            SMangaUpdate(manga, chapters)
        override suspend fun getPageList(chapter: SChapter): List<Page> = emptyList()
    }

    private class ExampleNovels(private val text: Map<String, String>) : Base(4718291300457123401L, "Example Novels") {
        val isNovelSource = true
        suspend fun fetchPageText(page: Page): String {
            delay(1)
            return text[page.url] ?: error("no text for ${page.url}")
        }
    }

    private class ExampleComics : Base(4718291300457123402L, "Example Comics") {
        val isNovelSource = false
        @Suppress("unused")
        suspend fun fetchPageText(page: Page): String = ""
    }

    private class ExamplePlain : Base(4718291300457123403L, "Example Plain")

    private class ExampleBroken : Base(4718291300457123404L, "Example Broken") {
        val isNovelSource = true
    }

    private val texts: Map<String, String> by lazy {
        val novels = extension["sources"]!!.jsonArray.first().jsonObject
        novels["pageText"]!!.jsonObject.mapValues { (_, file) -> File(dir, file.jsonPrimitive.content).readText() }
    }

    private fun source(name: String): Source = when (name) {
        "ExampleNovels" -> ExampleNovels(texts)
        "ExampleComics" -> ExampleComics()
        "ExamplePlain" -> ExamplePlain()
        else -> ExampleBroken()
    }

    @Test
    fun `each source goes where the loader cases say`() {
        for (case in cases["loaderCases"]!!.jsonArray.map { it.jsonObject }) {
            val name = case["source"]!!.jsonPrimitive.content
            if (name == "*") continue
            val expect = case["expect"]!!.jsonObject
            val found = NovelSources.classify(source(name))
            val route = when (found.route) {
                NovelSources.Route.Novels -> "novels"
                NovelSources.Route.Manga -> "manga"
                NovelSources.Route.NotLoaded -> "notLoaded"
            }
            route shouldBe expect["route"]!!.jsonPrimitive.content
            expect["reason"]?.let { found.reason shouldBe it.jsonPrimitive.content }
            expect["sourceId"]?.let { source(name).id.toString() shouldBe it.jsonPrimitive.content }
        }
    }

    @Test
    fun `the extension has one novel source, two manga and one not loaded`() {
        val all = listOf("ExampleNovels", "ExampleComics", "ExamplePlain", "ExampleBroken").map { NovelSources.classify(source(it)).route }
        all.count { it == NovelSources.Route.Novels } shouldBe 1
        all.count { it == NovelSources.Route.Manga } shouldBe 2
        all.count { it == NovelSources.Route.NotLoaded } shouldBe 1
    }

    @Test
    fun `fetchPageText answers the page's text, suspend form or not`() {
        val novels = source("ExampleNovels")
        val page = Page(0, "https://novels.example.test/novel/example-gate/1")
        NovelSources.pageText(novels, page) shouldBe texts[page.url]
        val plain = object : Base(1, "Plain function") {
            val isNovelSource = true
            fun fetchPageText(page: Page): String = "text of ${page.url}"
        }
        NovelSources.classify(plain).route shouldBe NovelSources.Route.Novels
        NovelSources.pageText(plain, Page(0, "u")) shouldBe "text of u"
    }

    @Test
    fun `the host lists a novel source flagged and drops the one without a reader`() {
        val json = HostJson.source(source("ExampleNovels"), "pkg")
        json["novel"]?.jsonPrimitive?.content shouldBe "true"
        HostJson.source(source("ExampleComics"), "pkg")["novel"] shouldBe null
    }
}
