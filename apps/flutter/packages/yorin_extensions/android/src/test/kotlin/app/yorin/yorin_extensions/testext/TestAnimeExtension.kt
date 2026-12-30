package app.yorin.yorin_extensions.testext

import eu.kanade.tachiyomi.animesource.AnimeSource
import eu.kanade.tachiyomi.animesource.AnimeSourceFactory
import eu.kanade.tachiyomi.animesource.model.AnimeFilter
import eu.kanade.tachiyomi.animesource.model.AnimeFilterList
import eu.kanade.tachiyomi.animesource.model.AnimesPage
import eu.kanade.tachiyomi.animesource.model.ChapterType
import eu.kanade.tachiyomi.animesource.model.Hoster
import eu.kanade.tachiyomi.animesource.model.SAnime
import eu.kanade.tachiyomi.animesource.model.SEpisode
import eu.kanade.tachiyomi.animesource.model.TimeStamp
import eu.kanade.tachiyomi.animesource.model.Track
import eu.kanade.tachiyomi.animesource.model.Video
import eu.kanade.tachiyomi.animesource.online.AnimeHttpSource
import eu.kanade.tachiyomi.network.GET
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
 * A tiny Aniyomi extension (extensions-lib 16: hosters, then videos), loaded by name the way the host loads an APK's
 * `tachiyomi.animeextension.class`, over [TestAnimeSite].
 */
class TestAnimeSourceFactory : AnimeSourceFactory {
    override fun createSources(): List<AnimeSource> = listOf(TestAnimeSource())
}

class TestAnimeSource : AnimeHttpSource() {
    override val name = "Example Anime"
    override val lang = "en"
    override val baseUrl = TestAnimeSite.BASE
    override val supportsLatest = true
    override val client: OkHttpClient = OkHttpClient.Builder().addInterceptor(TestAnimeSite).build()

    override fun headersBuilder() = Headers.Builder().add("Referer", "$baseUrl/")

    override fun popularAnimeRequest(page: Int) = GET("$baseUrl/list?page=$page", headers)
    override fun popularAnimeParse(response: Response): AnimesPage {
        val document = response.asJsoup()
        val animes = document.select("a.anime").map { a ->
            SAnime.create().apply {
                url = a.attr("href")
                title = a.text()
                thumbnail_url = a.attr("data-cover")
            }
        }
        return AnimesPage(animes, document.selectFirst(".next") != null)
    }

    override fun latestUpdatesRequest(page: Int) = popularAnimeRequest(page)
    override fun latestUpdatesParse(response: Response) = popularAnimeParse(response)

    override fun searchAnimeRequest(page: Int, query: String, filters: AnimeFilterList): Request {
        val studio = filters.filterIsInstance<StudioFilter>().firstOrNull()?.state.orEmpty()
        return GET("$baseUrl/list?page=$page&q=$query&studio=$studio", headers)
    }
    override fun searchAnimeParse(response: Response) = popularAnimeParse(response)

    override fun getFilterList() = AnimeFilterList(AnimeFilter.Header("Search"), StudioFilter())

    override fun animeDetailsParse(response: Response) = SAnime.create().apply {
        val document = response.asJsoup()
        author = document.selectFirst(".studio")?.text()
        description = document.selectFirst(".description")?.text()
        genre = "Action, Drama"
        status = SAnime.COMPLETED
        initialized = true
    }

    override fun episodeListParse(response: Response) = response.asJsoup().select("a.episode").map { a ->
        SEpisode.create().apply {
            url = a.attr("href")
            name = a.text()
            episode_number = a.attr("data-number").toFloat()
            date_upload = 1_700_000_000_000L
        }
    }

    override fun hosterListParse(response: Response) = response.asJsoup().select("a.hoster").map { a ->
        Hoster(hosterUrl = a.attr("href"), hosterName = a.text())
    }

    override fun videoListParse(response: Response, hoster: Hoster): List<Video> =
        response.asJsoup().select("source").map { s ->
            Video(
                videoUrl = s.attr("src"),
                videoTitle = s.attr("title"),
                resolution = s.attr("data-height").toIntOrNull(),
                headers = Headers.headersOf("Referer", "${TestAnimeSite.BASE}/embed"),
                subtitleTracks = listOf(Track("${TestAnimeSite.BASE}/subs/en.vtt", "English")),
                timestamps = listOf(TimeStamp(0.0, 90.0, "Opening", ChapterType.Opening)),
            )
        }

    class StudioFilter : AnimeFilter.Text("Studio")
}

/** The site the test anime source reads: canned pages, answered by an interceptor (no sockets). */
object TestAnimeSite : Interceptor {
    const val BASE = "https://anime.test"
    val requests = mutableListOf<Request>()
    var failNext = false

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        requests += request
        val url = request.url
        val (code, body) = when {
            failNext -> {
                failNext = false
                500 to "down"
            }
            url.encodedPath == "/list" -> {
                val suffix = listOfNotNull(url.queryParameter("q"), url.queryParameter("studio"))
                    .filter { it.isNotEmpty() }.joinToString(" ")
                val title = if (suffix.isEmpty()) "One" else "One $suffix"
                200 to """<a class="anime" href="/anime/1" data-cover="$BASE/cover/1.jpg">$title</a><span class="next"></span>"""
            }
            url.encodedPath == "/anime/1" -> 200 to
                """<p class="studio">Studio X</p><p class="description">About one.</p>
                   <a class="episode" href="/episode/2" data-number="2">Episode 2</a>
                   <a class="episode" href="/episode/1" data-number="1">Episode 1</a>"""
            url.encodedPath == "/episode/2" -> 200 to
                """<a class="hoster" href="$BASE/hoster/a">Alpha</a><a class="hoster" href="$BASE/hoster/b">Beta</a>"""
            url.encodedPath == "/hoster/a" -> 200 to
                """<source src="$BASE/v/a720.m3u8" title="Alpha 720p" data-height="720"><source src="$BASE/v/a1080.m3u8" title="1080p" data-height="1080">"""
            url.encodedPath == "/hoster/b" -> 500 to "broken hoster"
            else -> 404 to "missing"
        }
        return Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(code)
            .message("canned")
            .header("Content-Type", "text/html")
            .body(body.toByteArray().toResponseBody("text/html".toMediaType()))
            .build()
    }
}
