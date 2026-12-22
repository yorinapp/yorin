package mihon.feature.yorinserver

import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import eu.kanade.tachiyomi.source.model.UpdateStrategy
import eu.kanade.tachiyomi.source.online.HttpSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.supervisorScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import java.io.IOException
import java.util.Base64

@Serializable
private class HostManga(
    val url: String? = null,
    val title: String? = null,
    val artist: String? = null,
    val author: String? = null,
    val description: String? = null,
    val genre: String? = null,
    val status: Int = SManga.UNKNOWN,
    val thumbnailUrl: String? = null,
    val updateStrategy: String? = null,
    val initialized: Boolean = false,
    val memo: JsonObject? = null,
)

@Serializable
private class HostMangasPage(val mangas: List<HostManga> = emptyList(), val hasNextPage: Boolean = false)

@Serializable
private class HostChapter(
    val url: String,
    val name: String = "",
    val dateUpload: Long = 0,
    val chapterNumber: Float = -1f,
    val scanlator: String? = null,
    val memo: JsonObject? = null,
)

@Serializable
private class HostImage(val contentType: String? = null, val data: String)

@Serializable
private class HostPage(val index: Int = 0, val url: String = "", val imageUrl: String? = null)

/**
 * One source of a Yorin server's Mihon extension host (`mihon/call`). To the app it is an ordinary [HttpSource]: the
 * extension runs on the server, and every call goes through [call]. Source ids are the extensions' own, so the same
 * extension installed here or on a server is the same source for the library.
 */
class YorinMihonSource(
    val serverId: Long,
    val serverName: String,
    val remote: YorinMihonSourceRecord,
    private val call: suspend (method: String, args: JsonObject) -> JsonElement,
    httpClient: OkHttpClient,
) : HttpSource() {

    private val json = Json { ignoreUnknownKeys = true }

    // Page images and covers are fetched by the host, which applies the Referer and headers the extension needs.
    override val client: OkHttpClient = httpClient.newBuilder().addInterceptor(::hostImage).build()

    private fun hostImage(chain: Interceptor.Chain): Response {
        val request = chain.request()
        val answer = try {
            runBlocking {
                call(
                    "image",
                    buildJsonObject {
                        put("source", remote.id)
                        put(
                            "page",
                            buildJsonObject {
                                put("index", 0)
                                put("url", "")
                                put("imageUrl", request.url.toString())
                            },
                        )
                    },
                )
            }
        } catch (e: CancellationException) {
            throw IOException("Cancelled", e)
        } catch (e: IOException) {
            throw e
        } catch (e: Exception) {
            throw IOException(e.message, e)
        }
        val image = json.decodeFromJsonElement(HostImage.serializer(), answer)
        val type = image.contentType?.toMediaTypeOrNull()
        return Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(200)
            .message("OK")
            .apply { image.contentType?.let { header("Content-Type", it) } }
            .body(Base64.getDecoder().decode(image.data).toResponseBody(type))
            .build()
    }

    override val id: Long = remote.id.toLong()
    override val name: String = remote.name
    override val lang: String = remote.lang
    override val baseUrl: String = remote.baseUrl ?: "yorin-server://$serverId"
    override val supportsLatest: Boolean = remote.supportsLatest

    override suspend fun getPopularManga(page: Int): MangasPage = browse("popular", page)

    override suspend fun getLatestUpdates(page: Int): MangasPage = browse("latest", page)

    override suspend fun getSearchManga(page: Int, query: String, filters: FilterList): MangasPage =
        if (query.isBlank()) getPopularManga(page) else browse("search", page, query)

    private suspend fun browse(method: String, page: Int, query: String? = null): MangasPage {
        val answer = json.decodeFromJsonElement(
            HostMangasPage.serializer(),
            call(
                method,
                buildJsonObject {
                    put("source", remote.id)
                    put("page", page)
                    if (query != null) put("query", query)
                },
            ),
        )
        return MangasPage(answer.mangas.map { it.toSManga() }, answer.hasNextPage)
    }

    override suspend fun getMangaUpdate(
        manga: SManga,
        chapters: List<SChapter>,
        fetchDetails: Boolean,
        fetchChapters: Boolean,
    ): SMangaUpdate = supervisorScope {
        val details = if (fetchDetails) async { details(manga) } else null
        val list = if (fetchChapters) async { chapters(manga) } else null
        SMangaUpdate(details?.await() ?: manga, list?.await() ?: chapters)
    }

    private suspend fun details(manga: SManga): SManga {
        val answer = call(
            "details",
            buildJsonObject {
                put("source", remote.id)
                put("manga", mangaArg(manga))
            },
        )
        return json.decodeFromJsonElement(HostManga.serializer(), answer).toSManga(manga).also {
            it.memo = manga.memo
        }
    }

    private suspend fun chapters(manga: SManga): List<SChapter> {
        val answer = call(
            "chapters",
            buildJsonObject {
                put("source", remote.id)
                put("manga", mangaArg(manga))
            },
        )
        return json.decodeFromJsonElement(ListSerializer(HostChapter.serializer()), answer).map { c ->
            SChapter.create().also {
                it.url = c.url
                it.name = c.name
                it.date_upload = c.dateUpload
                it.chapter_number = c.chapterNumber
                it.scanlator = c.scanlator
                c.memo?.let { memo -> it.memo = memo }
            }
        }
    }

    override suspend fun getPageList(chapter: SChapter): List<Page> {
        val answer = call(
            "pages",
            buildJsonObject {
                put("source", remote.id)
                put("chapter", chapterArg(chapter))
            },
        )
        return json.decodeFromJsonElement(ListSerializer(HostPage.serializer()), answer)
            .map { Page(it.index, it.url, it.imageUrl) }
    }

    private fun mangaArg(manga: SManga): JsonObject = buildJsonObject {
        put("url", manga.url)
        put("title", manga.title)
        put("artist", manga.artist)
        put("author", manga.author)
        put("description", manga.description)
        put("genre", manga.genre)
        put("status", manga.status)
        put("thumbnailUrl", manga.thumbnail_url)
        put("updateStrategy", manga.update_strategy.name)
        put("initialized", manga.initialized)
        put("memo", json.encodeToJsonElement(JsonObject.serializer(), manga.memo))
    }

    private fun chapterArg(chapter: SChapter): JsonObject = buildJsonObject {
        put("url", chapter.url)
        put("name", chapter.name)
        put("dateUpload", chapter.date_upload)
        put("chapterNumber", chapter.chapter_number)
        put("scanlator", chapter.scanlator)
        put("memo", json.encodeToJsonElement(JsonObject.serializer(), chapter.memo))
    }

    private fun HostManga.toSManga(fallback: SManga? = null): SManga = SManga.create().also {
        it.url = url ?: fallback?.url.orEmpty()
        it.title = title ?: fallback?.title.orEmpty()
        it.artist = artist
        it.author = author
        it.description = description
        it.genre = genre
        it.status = status
        it.thumbnail_url = thumbnailUrl
        it.update_strategy = UpdateStrategy.entries.firstOrNull { s -> s.name == updateStrategy }
            ?: UpdateStrategy.ALWAYS_UPDATE
        it.initialized = initialized
        memo?.let { m -> it.memo = m }
    }

    override fun getMangaUrl(manga: SManga): String = baseUrl

    override fun getChapterUrl(chapter: SChapter): String = baseUrl

    override fun toString(): String = "$name (${lang.uppercase()}, Yorin server · $serverName)"
}
