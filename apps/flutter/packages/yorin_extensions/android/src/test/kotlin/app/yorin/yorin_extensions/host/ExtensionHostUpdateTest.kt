package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import eu.kanade.tachiyomi.source.online.HttpSource
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.delay
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Request
import okhttp3.Response
import org.junit.jupiter.api.Test
import java.util.concurrent.atomic.AtomicInteger

/** `update` is native's one `getMangaUpdate` call, and never overlaps itself on a source (Keiyoushi throws if it does). */
class ExtensionHostUpdateTest {

    /** Throws, as Keiyoushi's guard does, when a second `getMangaUpdate` starts before the first has finished. */
    private class GuardedSource : HttpSource() {
        override val name = "Guarded"
        override val lang = "en"
        override val baseUrl = "https://guarded.test"
        override val supportsLatest = false
        val running = AtomicInteger()
        val calls = mutableListOf<Triple<List<String>, Boolean, Boolean>>()

        override suspend fun getMangaUpdate(
            manga: SManga,
            chapters: List<SChapter>,
            fetchDetails: Boolean,
            fetchChapters: Boolean,
        ): SMangaUpdate {
            check(running.incrementAndGet() == 1) { "getMangaUpdate must not be called concurrently for same manga" }
            try {
                calls += Triple(chapters.map { it.url }, fetchDetails, fetchChapters)
                delay(50)
                val updated = SManga.create().apply {
                    url = manga.url
                    title = manga.title
                    author = "Someone"
                    initialized = true
                }
                val fetched = if (fetchChapters) {
                    listOf(SChapter.create().apply { url = "/c/2"; name = "Chapter 2" })
                } else {
                    emptyList()
                }
                return SMangaUpdate(if (fetchDetails) updated else manga, fetched)
            } finally {
                running.decrementAndGet()
            }
        }

        override fun popularMangaRequest(page: Int): Request = throw UnsupportedOperationException()
        override fun popularMangaParse(response: Response) = throw UnsupportedOperationException()
        override fun searchMangaRequest(page: Int, query: String, filters: eu.kanade.tachiyomi.source.model.FilterList): Request =
            throw UnsupportedOperationException()
        override fun searchMangaParse(response: Response) = throw UnsupportedOperationException()
        override fun latestUpdatesRequest(page: Int): Request = throw UnsupportedOperationException()
        override fun latestUpdatesParse(response: Response) = throw UnsupportedOperationException()
        override fun mangaDetailsParse(response: Response): SManga = throw UnsupportedOperationException()
        override fun chapterListParse(response: Response): List<SChapter> = throw UnsupportedOperationException()
        override fun pageListParse(response: Response) = throw UnsupportedOperationException()
        override fun imageUrlParse(response: Response): String = throw UnsupportedOperationException()
    }

    private class Registry(val source: GuardedSource) : ExtensionRegistry {
        override fun installed() = listOf(
            LoadedExtension("x.guarded", "Guarded", "1", 1, 1.4, "SAFE", emptyList(), listOf(source)),
        )
        override fun install(args: JsonObject) = throw HostException("unsupported", "not in tests")
        override fun uninstall(pkgName: String) = throw HostException("notInstalled", pkgName)
        override fun repo(url: String): JsonElement = throw HostException("unsupported", "not in tests")
    }

    private val source = GuardedSource()
    private val host = ExtensionHost(Registry(source), ImageFiles(java.nio.file.Files.createTempDirectory("img").toFile()))

    private fun call(method: String, args: String): JsonObject =
        Json.parseToJsonElement(host.call(method, args)).jsonObject.also { assert("error" !in it) { "$method failed: $it" } }

    @Test
    fun `update is one call with the stored chapters and answers manga and chapters`() {
        val id = source.id
        val answer = call(
            "update",
            """{"source":"$id","manga":{"url":"/m/1","title":"One"},"chapters":[{"url":"/c/1","name":"Chapter 1"}]}""",
        ).getValue("result").jsonObject
        source.calls shouldBe listOf(Triple(listOf("/c/1"), true, true))
        answer.getValue("manga").jsonObject.getValue("author").jsonPrimitive.content shouldBe "Someone"
        answer.getValue("chapters").jsonArray.single().jsonObject.getValue("url").jsonPrimitive.content shouldBe "/c/2"
    }

    @Test
    fun `fetchDetails and fetchChapters can be switched off`() {
        val id = source.id
        val answer = call(
            "update",
            """{"source":"$id","manga":{"url":"/m/1","title":"One"},"fetchDetails":false,"fetchChapters":false}""",
        ).getValue("result").jsonObject
        source.calls shouldBe listOf(Triple(emptyList<String>(), false, false))
        answer.getValue("chapters").jsonArray.size shouldBe 0
    }

    @Test
    fun `overlapping updates, details and chapters wait for each other instead of tripping the source's guard`() {
        val id = source.id
        val manga = """{"url":"/m/1","title":"One"}"""
        val answers = listOf(
            """{"source":"$id","manga":$manga}""" to "update",
            """{"source":"$id","manga":$manga}""" to "details",
            """{"source":"$id","manga":$manga}""" to "chapters",
            """{"source":"$id","manga":$manga}""" to "update",
        ).map { (args, method) ->
            var result: String? = null
            val thread = Thread { result = host.call(method, args) }.also { it.start() }
            Triple(method, thread) { result }
        }
        answers.forEach { it.second.join() }
        answers.forEach { (method, _, result) ->
            val parsed = Json.parseToJsonElement(result()!!).jsonObject
            check("error" !in parsed) { "$method failed: $parsed" }
        }
        source.calls.size shouldBe 4
    }
}
