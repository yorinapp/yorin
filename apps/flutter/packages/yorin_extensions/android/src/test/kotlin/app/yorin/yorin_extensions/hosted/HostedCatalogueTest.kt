package app.yorin.yorin_extensions.hosted

import app.yorin.sourcehosts.HostedChapter
import app.yorin.sourcehosts.HostedManga
import app.yorin.sourcehosts.HostedMangaPage
import app.yorin.sourcehosts.HostedMangaSource
import app.yorin.sourcehosts.HostedNovel
import app.yorin.sourcehosts.HostedNovelChapter
import app.yorin.sourcehosts.HostedNovelItem
import app.yorin.sourcehosts.HostedNovelSource
import app.yorin.sourcehosts.HostedPage
import app.yorin.sourcehosts.HostedSourceInfo
import app.yorin.yorin_extensions.host.HostJson
import app.yorin.yorin_extensions.host.NovelSources
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import io.kotest.matchers.shouldBe
import java.io.File
import org.junit.jupiter.api.io.TempDir
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.Json
import app.yorin.yorin_extensions.host.LoadedExtension
import app.yorin.yorin_extensions.host.ImageFiles
import app.yorin.yorin_extensions.host.ExtensionRegistry
import app.yorin.yorin_extensions.host.ExtensionHost
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Headers
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Test

/**
 * The step 4 formats as the extension host sees them (contracts/source-shims/README.md "The step 4 host library"): a
 * hosted Kotatsu parser is a manga source, a hosted Shosetsu or IReader source is a Tsundoku-shaped novel source, so the
 * Dart side reads them with the code it has. The sources here are fakes; the formats' own cases run in
 * apps/android/source-hosts against contracts/fixtures/sources.
 */
class HostedCatalogueTest {
    private val client = OkHttpClient()
    private val headers = Headers.headersOf("User-Agent", "test")

    private class Comics : HostedMangaSource {
        override val info = HostedSourceInfo(11L, "Example Comics", "en", "kotatsu", "manga", supportsLatest = true, baseUrl = "https://comics.example.test")
        override suspend fun popular(page: Int) = HostedMangaPage(listOf(HostedManga("/m/1", "One", genres = listOf("A", "B"), thumbnailUrl = "c.jpg")), true)
        override suspend fun latest(page: Int) = HostedMangaPage(emptyList(), false)
        override suspend fun search(query: String, page: Int) = HostedMangaPage(listOf(HostedManga("/m/2", query)), false)
        override suspend fun details(manga: HostedManga) = manga.copy(description = "About", initialized = true)
        override suspend fun chapters(manga: HostedManga) = listOf(HostedChapter("/c/2", "Two", 5L, 2f), HostedChapter("/c/1", "One", 4L, 1f))
        override suspend fun pages(chapter: HostedChapter) = listOf(HostedPage(0, "/p/0"), HostedPage(1, "/p/1", "https://i.example.test/1.jpg"))
        override suspend fun imageUrl(page: HostedPage) = "https://i.example.test/${page.index}.jpg"
    }

    private class Novels : HostedNovelSource {
        override val info = HostedSourceInfo(12L, "Example Novels", "en", "shosetsu", "novels", baseUrl = "https://novels.example.test")
        override suspend fun popular(page: Int) = listOf(HostedNovelItem("Gate", "/n/gate", "g.jpg"))
        override suspend fun search(query: String, page: Int) = emptyList<HostedNovelItem>()
        override suspend fun details(path: String) = HostedNovel(
            path = path,
            name = "Gate",
            status = "Completed",
            genres = "Fantasy, Road",
            chapters = listOf(HostedNovelChapter("Chapter 1", "/n/gate/1", null, 1.0), HostedNovelChapter("Chapter 2", "/n/gate/2", "2024-01-02T00:00:00Z", 2.0)),
        )
        override suspend fun chapterText(path: String) = "<p>Text of $path</p>"
    }

    @Test
    fun `a Kotatsu parser lists, opens and reads as a manga source`(): Unit = runBlocking {
        val source = HostedCatalogue(Comics(), client, headers)
        source.id shouldBe 11L
        source.supportsLatest shouldBe true
        NovelSources.classify(source).route shouldBe NovelSources.Route.Manga
        val popular = source.getPopularManga(1)
        popular.hasNextPage shouldBe true
        popular.mangas.single().genre shouldBe "A, B"
        val update = source.getMangaUpdate(SManga.create().apply { url = "/m/1"; title = "One" }, emptyList(), true, true)
        update.manga.description shouldBe "About"
        update.chapters.map { it.url } shouldBe listOf("/c/2", "/c/1")
        val pages = source.getPageList(SChapter.create().apply { url = "/c/1" })
        pages.map { it.imageUrl } shouldBe listOf(null, "https://i.example.test/1.jpg")
        source.imageUrl(pages[0]) shouldBe "https://i.example.test/0.jpg"
        HostJson.source(source, "kotatsu:example")["baseUrl"]!!.jsonPrimitive.content shouldBe "https://comics.example.test"
        HostJson.source(source, "kotatsu:example").containsKey("novel") shouldBe false
    }

    @Test
    fun `a Shosetsu or IReader source is a Tsundoku-shaped novel source`(): Unit = runBlocking {
        val source = HostedNovelCatalogue(Novels(), client, headers)
        NovelSources.classify(source).route shouldBe NovelSources.Route.Novels
        HostJson.source(source, "shosetsu:12")["novel"]!!.jsonPrimitive.content shouldBe "true"
        source.getPopularManga(1).mangas.single().url shouldBe "/n/gate"

        val update = source.getMangaUpdate(SManga.create().apply { url = "/n/gate" }, emptyList(), true, true)
        update.manga.status shouldBe SManga.COMPLETED
        // Mihon lists newest first; the novel's own order is oldest first.
        update.chapters.map { it.url } shouldBe listOf("/n/gate/2", "/n/gate/1")
        update.chapters.first().date_upload shouldBe 1704153600000L

        val pages = source.getPageList(update.chapters.first())
        pages.single().url shouldBe "/n/gate/2"
        NovelSources.pageText(source, Page(0, "/n/gate/2")) shouldBe "<p>Text of /n/gate/2</p>"
        source.getFilterList().size shouldBe FilterList().size
    }

    @Test
    fun `settings are stored per source, validated and read back by the parser`() {
        val store = java.util.HashMap<String, Any>()
        val prefs = FakePrefs(store)
        var reloads = 0
        val settings = HostedSettingsStore(prefs) { reloads++ }
        val source = HostedCatalogue(Comics(), client, headers, settings)
        val answer = source.preferences(
            kotlinx.serialization.json.buildJsonObject {
                put("domain", "mirror.example.test")
                put("show_suspicious", true)
            },
        ).jsonObject
        answer["rejected"]!!.toString() shouldBe "[]"
        reloads shouldBe 1
        settings.value(11L, "domain") shouldBe "mirror.example.test"
        settings.value(11L, "show_suspicious") shouldBe true
        settings.value(12L, "domain") shouldBe null

        val bad = source.preferences(kotlinx.serialization.json.buildJsonObject { put("domain", "https://x.example.test/a"); put("nope", "x") }).jsonObject
        bad["rejected"]!!.toString() shouldBe "[\"domain\",\"nope\"]"
        reloads shouldBe 1
        settings.value(11L, "domain") shouldBe "mirror.example.test"

        HostJson.source(source, "kotatsu:example")["configurable"]!!.jsonPrimitive.content shouldBe "true"
    }

    @Test
    fun `the first source of an id is listed, and a legacy id reaches its source`(@TempDir cache: File) {
        class Moved(val name: String) : HostedNovelSource by Novels() {
            override val info = HostedSourceInfo(13L, name, "en", "ireader", "novels")
            override val legacyIds = listOf(5L)
        }
        val sources = listOf(Moved("First"), Moved("Second")).map { HostedNovelCatalogue(it, client, headers) }
        val extension = LoadedExtension("ireader.example", "Example", "1", 1, 1.0, "SAFE", emptyList(), sources)
        val warnings = mutableListOf<String>()
        val registry = object : ExtensionRegistry {
            override fun installed() = listOf(extension)
            override fun install(args: JsonObject) = extension
            override fun uninstall(pkgName: String) = JsonPrimitive(true)
            override fun repo(url: String) = JsonPrimitive(url)
        }
        val host = ExtensionHost(registry, ImageFiles(cache), warn = { warnings += it })

        val listed = Json.parseToJsonElement(host.call("sources", "{}")).jsonObject.getValue("result").jsonArray
        listed.map { it.jsonObject.getValue("name").jsonPrimitive.content } shouldBe listOf("First")
        listed.single().jsonObject.getValue("legacyIds").jsonArray.map { it.jsonPrimitive.content } shouldBe listOf("5")
        warnings.size shouldBe 1

        val answer = host.call("pageText", """{"source":"5","page":{"index":0,"url":"/n/gate/1"}}""")
        answer shouldBe """{"result":{"text":"<p>Text of /n/gate/1</p>"}}"""
    }
}

/** Just enough of SharedPreferences for the settings store. */
private class FakePrefs(private val values: MutableMap<String, Any>) : android.content.SharedPreferences {
    override fun getAll(): MutableMap<String, *> = values
    override fun getString(key: String, defValue: String?) = values[key] as? String ?: defValue
    override fun getStringSet(key: String, defValues: MutableSet<String>?) = defValues
    override fun getInt(key: String, defValue: Int) = defValue
    override fun getLong(key: String, defValue: Long) = defValue
    override fun getFloat(key: String, defValue: Float) = defValue
    override fun getBoolean(key: String, defValue: Boolean) = values[key] as? Boolean ?: defValue
    override fun contains(key: String) = values.containsKey(key)
    override fun registerOnSharedPreferenceChangeListener(listener: android.content.SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
    override fun unregisterOnSharedPreferenceChangeListener(listener: android.content.SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
    override fun edit(): android.content.SharedPreferences.Editor = object : android.content.SharedPreferences.Editor {
        private val pending = HashMap<String, Any?>()
        override fun putString(key: String, value: String?) = apply { pending[key] = value }
        override fun putStringSet(key: String, values: MutableSet<String>?) = apply { pending[key] = values }
        override fun putInt(key: String, value: Int) = apply { pending[key] = value }
        override fun putLong(key: String, value: Long) = apply { pending[key] = value }
        override fun putFloat(key: String, value: Float) = apply { pending[key] = value }
        override fun putBoolean(key: String, value: Boolean) = apply { pending[key] = value }
        override fun remove(key: String) = apply { pending[key] = null }
        override fun clear() = apply { values.clear() }
        override fun commit(): Boolean { apply(); return true }
        override fun apply() {
            for ((k, v) in pending) if (v == null) values.remove(k) else values[k] = v
            pending.clear()
        }
    }
}
