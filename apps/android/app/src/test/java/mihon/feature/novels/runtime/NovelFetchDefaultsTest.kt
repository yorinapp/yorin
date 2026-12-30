package mihon.feature.novels.runtime

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test

/**
 * LNReader's `@libs/fetch` adds `Accept`, `Accept-Language` and `Sec-Fetch-Mode` to every request, and some sites answer
 * a request without them with a 403 (the plugin then listed nothing). The fake site here does the same.
 */
class NovelFetchDefaultsTest {

    private val plugin = """
        const { fetchApi } = require("@libs/fetch");
        exports.default = {
            id: "p", name: "P", version: "1", site: "https://novels.example", filters: {},
            async popularNovels() {
                const response = await fetchApi("https://novels.example/api/list");
                if (!response.ok) return [];
                const data = await response.json();
                return data.items.map((name) => ({ name, path: "/" + name }));
            },
            async searchNovels() { return []; },
            async parseNovel() { return {}; },
            async parseChapter() { return ""; },
        };
    """.trimIndent()

    private val picky = Interceptor { chain ->
        val request = chain.request()
        val ok = request.header("Accept-Language") != null && request.header("Accept") == "*/*"
        Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(if (ok) 200 else 403)
            .message("fake")
            .body(
                (if (ok) """{"items":["one","two"]}""" else "denied").toResponseBody("application/json".toMediaType()),
            )
            .build()
    }

    @Test
    fun `fetchApi sends LNReader's default headers`() {
        val novel = runBlocking {
            NovelPlugin.load(
                NovelTestSupport.scripts,
                plugin,
                "p",
                InMemoryNovelPluginStorage(),
                NovelTestSupport.environment(OkHttpClient.Builder().addInterceptor(picky).build()),
            ).use { it.popularNovels(1) }
        }
        novel.map { it.name } shouldBe listOf("one", "two")
    }
}
