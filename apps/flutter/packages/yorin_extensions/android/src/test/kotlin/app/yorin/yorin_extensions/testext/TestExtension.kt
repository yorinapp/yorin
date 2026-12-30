package app.yorin.yorin_extensions.testext

import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.SourceFactory
import eu.kanade.tachiyomi.source.model.Filter
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.online.HttpSource
import eu.kanade.tachiyomi.util.asJsoup
import okhttp3.Headers
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody

/**
 * A tiny extension compiled against the source API, as a real one is against extensions-lib: a factory with two
 * sources over [TestSite], loaded by name the way the host loads an APK's `tachiyomi.extension.class`.
 */
class TestSourceFactory : SourceFactory {
    override fun createSources(): List<Source> = listOf(TestSource("en"), TestSource("fr", latest = false))
}

class TestSource(override val lang: String, private val latest: Boolean = true) : HttpSource() {
    override val name = "Example Source"
    override val baseUrl = TestSite.BASE
    override val supportsLatest get() = latest
    override val client: OkHttpClient = OkHttpClient.Builder().addInterceptor(TestSite).build()

    override fun headersBuilder() = Headers.Builder().add("Referer", "$baseUrl/")

    override fun popularMangaRequest(page: Int) = GET("$baseUrl/list?page=$page", headers)
    override fun popularMangaParse(response: Response): MangasPage {
        val document = response.asJsoup()
        val mangas = document.select("a.manga").map { a ->
            SManga.create().apply {
                url = a.attr("href")
                title = a.text()
                thumbnail_url = a.attr("data-cover")
            }
        }
        return MangasPage(mangas, document.selectFirst(".next") != null)
    }

    override fun latestUpdatesRequest(page: Int) = popularMangaRequest(page)
    override fun latestUpdatesParse(response: Response) = popularMangaParse(response)

    override fun searchMangaRequest(page: Int, query: String, filters: FilterList): Request {
        val author = filters.filterIsInstance<AuthorFilter>().firstOrNull()?.state.orEmpty()
        return GET("$baseUrl/list?page=$page&q=$query&author=$author", headers)
    }
    override fun searchMangaParse(response: Response) = popularMangaParse(response)

    override fun getFilterList() = FilterList(Filter.Header("Search"), AuthorFilter())

    override fun mangaDetailsParse(response: Response) = SManga.create().apply {
        val document = response.asJsoup()
        author = document.selectFirst(".author")?.text()
        description = document.selectFirst(".description")?.text()
        status = SManga.COMPLETED
        initialized = true
    }

    override fun chapterListParse(response: Response) = response.asJsoup().select("a.chapter").map { a ->
        SChapter.create().apply {
            url = a.attr("href")
            name = a.text()
            chapter_number = a.attr("data-number").toFloat()
            date_upload = 1_700_000_000_000L
        }
    }

    override fun pageListParse(response: Response) = response.asJsoup().select("img").mapIndexed { i, img ->
        Page(i, imageUrl = img.attr("src"))
    }

    override fun imageUrlParse(response: Response) = throw UnsupportedOperationException()

    class AuthorFilter : Filter.Text("Author")
}

/** The site the test source reads: canned pages, answered by an interceptor (no sockets). */
object TestSite : Interceptor {
    const val BASE = "https://example.test"
    val requests = mutableListOf<Request>()
    var failNext = false

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        requests += request
        val url = request.url
        val (code, type, body) = when {
            failNext -> {
                failNext = false
                Triple(500, "text/plain", "down".toByteArray())
            }
            url.encodedPath == "/list" -> Triple(200, "text/html", list(url.queryParameter("q"), url.queryParameter("author")))
            url.encodedPath == "/manga/1" -> Triple(
                200,
                "text/html",
                """<p class="author">Someone</p><p class="description">About one.</p>
                   <a class="chapter" href="/chapter/2" data-number="2">Chapter 2</a>
                   <a class="chapter" href="/chapter/1" data-number="1">Chapter 1</a>""".toByteArray(),
            )
            url.encodedPath == "/chapter/2" -> Triple(200, "text/html", """<img src="$BASE/img/0.png"><img src="$BASE/img/1.png">""".toByteArray())
            url.encodedPath.startsWith("/img/") -> Triple(200, "image/png", PNG)
            else -> Triple(404, "text/plain", "missing".toByteArray())
        }
        return Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(code)
            .message("canned")
            .header("Content-Type", type)
            .body(body.toResponseBody(type.toMediaType()))
            .build()
    }

    private fun list(query: String?, author: String?): ByteArray {
        val suffix = listOfNotNull(query?.takeIf { it.isNotEmpty() }, author?.takeIf { it.isNotEmpty() }).joinToString(" ")
        val title = if (suffix.isEmpty()) "One" else "One $suffix"
        return """<a class="manga" href="/manga/1" data-cover="$BASE/cover/1.jpg">$title</a><span class="next"></span>"""
            .toByteArray()
    }

    val PNG = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
}
