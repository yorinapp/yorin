package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.runBlocking
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelSourceRepo
import shiori.domain.novel.repository.NovelSourceRepoRepository
import java.io.IOException
import java.nio.file.Files

/** A plugin repository behind a browser check is still added, says where the check is, and loads once it is passed. */
class NovelRepoCheckTest {

    private val url = "https://novels.example.org/plugins.json"
    private val index = """[{"id":"novels.example","name":"Example","version":"1","url":"example.js"}]"""

    private class Repos : NovelSourceRepoRepository {
        val saved = mutableListOf<NovelSourceRepo>()
        override suspend fun getAll() = saved.toList()
        override suspend fun save(url: String, name: String, kind: String, now: Long) {
            saved.removeAll { it.url == url }
            saved += NovelSourceRepo(saved.size.toLong(), url, name, kind, now, saved.size.toLong())
        }
        override suspend fun remove(url: String) {
            saved.removeAll { it.url == url }
        }
        override suspend fun reorder(urls: List<String>) = Unit
    }

    private class Site(var answer: (okhttp3.Request) -> Triple<Int, Map<String, String>, String>) : Interceptor {
        override fun intercept(chain: Interceptor.Chain): Response {
            val request = chain.request()
            val (status, headers, body) = answer(request)
            return Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(status).message("x")
                .apply { headers.forEach { (k, v) -> header(k, v) } }
                .body(body.toResponseBody("text/html".toMediaType())).build()
        }
    }

    private val check = Triple(
        403,
        mapOf("cf-mitigated" to "challenge", "server" to "cloudflare"),
        "<title>Just a moment...</title>",
    )

    private fun manager(site: Site, repos: Repos): NovelSourceManager {
        val client = OkHttpClient.Builder().addInterceptor(site).build()
        return NovelSourceManager(
            repos = repos,
            store = NovelPluginStore(Files.createTempDirectory("novel-plugins").toFile().apply { deleteOnExit() }),
            fetcher = NovelRepoFetcher(client),
            scripts = { error("no plugin runs here") },
            storage = { error("no plugin runs here") },
            environment = NovelHostEnvironment(client, CoroutineScope(Job())),
        )
    }

    @Test
    fun `a repository behind a check is added and the check names its address`() = runBlocking<Unit> {
        val repos = Repos()
        val site = Site { check }
        val manager = manager(site, repos)

        val error = shouldThrow<NovelRuntimeException.Challenge> { manager.addRepository(" $url ") }
        error.url shouldBe url
        repos.saved.map { it.url } shouldContainExactly listOf(url)
        repos.saved.single().name shouldBe "novels.example.org"

        // Listed with its failure, which is passable: the check's address, and nothing else is lost.
        val (indexes, failures) = manager.allIndexResults()
        indexes.shouldBeEmpty()
        (failures.getValue(url) as NovelRuntimeException.Challenge).url shouldBe url
        manager.allIndexes().second.getValue(url).isNotBlank() shouldBe true

        // The check is passed (the web view stored its cookies): the same repository loads.
        site.answer = { Triple(200, emptyMap(), index) }
        val (loaded, remaining) = manager.allIndexResults()
        remaining.isEmpty() shouldBe true
        loaded.single().entries.map { it.pluginId } shouldContainExactly listOf("novels.example")
        manager.addRepository(url).entries.size shouldBe 1
    }

    @Test
    fun `a block page is named and not saved, a plain error stays a plain error`() = runBlocking<Unit> {
        val repos = Repos()
        val site = Site {
            Triple(403, emptyMap(), "<title>Sorry, you have been blocked</title> Cloudflare Ray ID: 1")
        }
        val manager = manager(site, repos)

        shouldThrow<NovelRuntimeException.Blocked> { manager.addRepository(url) }.url shouldBe url
        repos.saved.shouldBeEmpty()

        site.answer = { Triple(404, emptyMap(), "not found") }
        shouldThrow<IOException> { manager.fetchIndex(url) }.shouldBeInstanceOf<IOException>()
    }
}
