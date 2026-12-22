package eu.kanade.tachiyomi.data.track.myanimelist

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.data.track.anime.SavedEntry
import eu.kanade.tachiyomi.data.track.novel.NovelTrackerApi
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import okhttp3.FormBody
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import shiori.domain.novel.model.NovelTrack
import java.time.ZoneId

/**
 * MyAnimeList's novels on the manga tracker's login: `/v2/manga`, where MAL files light novels and novels
 * (`media_type` `light_novel` or `novel`).
 */
class MyAnimeListNovelApi(
    private val client: OkHttpClient,
    private val myAnimeList: MyAnimeList,
) : NovelTrackerApi {

    override val trackerId: Long = NovelTrackers.MAL
    override val name: String = "MyAnimeList"
    override val isLoggedIn: Boolean get() = myAnimeList.isLoggedIn

    override suspend fun search(query: String): List<AnimeSearchResult> =
        MyAnimeListNovelRequests.parseSearch(get(MyAnimeListNovelRequests.search(query)))

    override suspend fun getEntry(remoteId: Long): AnimeListEntry? =
        MyAnimeListNovelRequests.parseEntry(get(MyAnimeListNovelRequests.entry(remoteId)))

    override suspend fun save(track: NovelTrack): SavedEntry {
        val body = call(MyAnimeListNovelRequests.save(track))
        return SavedEntry(libraryId = null, updatedAt = MyAnimeListAnimeRequests.parseUpdatedAt(body))
    }

    override suspend fun delete(track: NovelTrack) {
        try {
            call(MyAnimeListNovelRequests.delete(track.remoteId))
        } catch (e: HttpException) {
            // Already gone from the list.
            if (e.code != 404) throw e
        }
    }

    override suspend fun list(): List<AnimeListEntry> {
        val entries = mutableListOf<AnimeListEntry>()
        var url: String? = MyAnimeListNovelRequests.list().url.toString()
        while (url != null) {
            val page = get(Request.Builder().url(url).get().build())
            entries += MyAnimeListNovelRequests.parseList(page)
            url = ((page["paging"] as? JsonObject)?.get("next") as? JsonPrimitive)?.takeIf { it.isString }?.content
        }
        return entries
    }

    private suspend fun get(request: Request): JsonObject = Json.parseToJsonElement(call(request)).jsonObject

    private suspend fun call(request: Request): String = withContext(Dispatchers.IO) {
        client.newCall(request).await().use { response ->
            if (response.code == 401) throw AnimeTrackerAuthException("MAL: login expired")
            val body = response.body.string()
            if (!response.isSuccessful) {
                if (body.contains("invalid_content")) throw MALTitleNotApproved()
                throw HttpException(response.code)
            }
            body
        }
    }
}

object MyAnimeListNovelRequests {
    private const val BASE = "https://api.myanimelist.net/v2"

    private const val SEARCH_FIELDS =
        "id,title,alternative_titles,num_chapters,main_picture,start_date,media_type,status"

    private const val LIST_STATUS_FIELDS =
        "status,score,num_chapters_read,is_rereading,updated_at,start_date,finish_date"

    /** Whether a MAL `media_type` is a novel (`light_novel`, `novel`). */
    fun isNovel(mediaType: String?): Boolean = mediaType?.contains("novel") == true

    fun search(query: String): Request = Request.Builder().url(
        "$BASE/manga".toHttpUrl().newBuilder()
            // MAL answers 400 to queries over 64 characters.
            .addQueryParameter("q", query.take(64))
            .addQueryParameter("limit", "25")
            .addQueryParameter("nsfw", "true")
            .addQueryParameter("fields", SEARCH_FIELDS)
            .build(),
    ).get().build()

    fun entry(remoteId: Long): Request = Request.Builder().url(
        "$BASE/manga/$remoteId".toHttpUrl().newBuilder()
            .addQueryParameter("fields", "$SEARCH_FIELDS,my_list_status{$LIST_STATUS_FIELDS}")
            .build(),
    ).get().build()

    fun save(track: NovelTrack, zone: ZoneId = ZoneId.systemDefault()): Request {
        val status = AnimeStatus.from(track.status) ?: AnimeStatus.WATCHING
        val form = FormBody.Builder()
            .add("status", statusName(status))
            .add("is_rereading", (status == AnimeStatus.REWATCHING).toString())
            .add("score", track.score.toInt().coerceIn(0, 10).toString())
            .add("num_chapters_read", track.lastChapterRead.toInt().toString())
            .add("start_date", MyAnimeListAnimeRequests.isoDate(track.startDate, zone))
            .add("finish_date", MyAnimeListAnimeRequests.isoDate(track.finishDate, zone))
            .build()
        return Request.Builder().url(listStatusUrl(track.remoteId)).patch(form).build()
    }

    fun delete(remoteId: Long): Request = Request.Builder().url(listStatusUrl(remoteId)).delete().build()

    fun list(): Request = Request.Builder().url(
        "$BASE/users/@me/mangalist".toHttpUrl().newBuilder()
            .addQueryParameter("fields", "$SEARCH_FIELDS,list_status{$LIST_STATUS_FIELDS}")
            .addQueryParameter("limit", "500")
            .addQueryParameter("nsfw", "true")
            .build(),
    ).get().build()

    private fun listStatusUrl(remoteId: Long): HttpUrl = "$BASE/manga/$remoteId/my_list_status".toHttpUrl()

    /** Rereading goes out as `reading` with `is_rereading`. */
    fun statusName(status: AnimeStatus): String = when (status) {
        AnimeStatus.WATCHING, AnimeStatus.REWATCHING -> "reading"
        AnimeStatus.COMPLETED -> "completed"
        AnimeStatus.ON_HOLD -> "on_hold"
        AnimeStatus.DROPPED -> "dropped"
        AnimeStatus.PLAN_TO_WATCH -> "plan_to_read"
    }

    fun status(name: String?, rereading: Boolean): AnimeStatus = when {
        rereading -> AnimeStatus.REWATCHING
        name == "completed" -> AnimeStatus.COMPLETED
        name == "on_hold" -> AnimeStatus.ON_HOLD
        name == "dropped" -> AnimeStatus.DROPPED
        name == "plan_to_read" -> AnimeStatus.PLAN_TO_WATCH
        else -> AnimeStatus.WATCHING
    }

    /** Novels only; a manga hit is left out. */
    fun parseSearch(root: JsonObject): List<AnimeSearchResult> =
        (root["data"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonObject)?.get("node") as? JsonObject }
            .mapNotNull(::searchResult)

    /** The user's entry for a novel; null when it is not listed (or is not a novel). */
    fun parseEntry(novel: JsonObject, zone: ZoneId = ZoneId.systemDefault()): AnimeListEntry? {
        val status = novel["my_list_status"] as? JsonObject ?: return null
        return listEntry(novel, status, zone)
    }

    fun parseList(root: JsonObject, zone: ZoneId = ZoneId.systemDefault()): List<AnimeListEntry> =
        (root["data"] as? JsonArray).orEmpty().mapNotNull { item ->
            val obj = item as? JsonObject ?: return@mapNotNull null
            val node = obj["node"] as? JsonObject ?: return@mapNotNull null
            val status = obj["list_status"] as? JsonObject ?: return@mapNotNull null
            listEntry(node, status, zone)
        }

    private fun searchResult(node: JsonObject): AnimeSearchResult? {
        val type = node.string("media_type")
        if (!isNovel(type)) return null
        val id = node.long("id") ?: return null
        val title = node.string("title") ?: return null
        val alt = node["alternative_titles"] as? JsonObject
        return AnimeSearchResult(
            remoteId = id,
            title = title,
            altTitles = (
                listOfNotNull(alt?.string("en"), alt?.string("ja")) +
                    (alt?.get("synonyms") as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.content }
                ).filter { it.isNotBlank() && it != title }.distinct(),
            cover = (node["main_picture"] as? JsonObject)?.let { it.string("large") ?: it.string("medium") },
            totalEpisodes = node.int("num_chapters") ?: 0,
            year = node.string("start_date")?.take(4)?.toIntOrNull(),
            format = type,
            remoteUrl = "https://myanimelist.net/manga/$id",
            malId = id,
        )
    }

    private fun listEntry(node: JsonObject, status: JsonObject, zone: ZoneId): AnimeListEntry? {
        val result = searchResult(node) ?: return null
        return AnimeListEntry(
            remoteId = result.remoteId,
            libraryId = null,
            title = result.title,
            status = status(
                status.string("status"),
                (status["is_rereading"] as? JsonPrimitive)?.booleanOrNull == true,
            ),
            progress = status.int("num_chapters_read") ?: 0,
            totalEpisodes = result.totalEpisodes,
            score = (status["score"] as? JsonPrimitive)?.doubleOrNull ?: 0.0,
            startDate = status.string("start_date")?.let { MyAnimeListAnimeRequests.parseDate(it, zone) } ?: 0,
            finishDate = status.string("finish_date")?.let { MyAnimeListAnimeRequests.parseDate(it, zone) } ?: 0,
            updatedAt = status.string("updated_at")?.let(::isoInstant) ?: 0,
            private = false,
            remoteUrl = result.remoteUrl,
            altTitles = result.altTitles,
            malId = result.remoteId,
            cover = result.cover,
            year = result.year,
            format = result.format,
        )
    }

    private fun isoInstant(value: String): Long =
        runCatching { java.time.OffsetDateTime.parse(value).toInstant().toEpochMilli() }.getOrDefault(0)

    private fun JsonObject.string(key: String): String? =
        (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
    private fun JsonObject.int(key: String): Int? = (this[key] as? JsonPrimitive)?.intOrNull
    private fun JsonObject.long(key: String): Long? = (this[key] as? JsonPrimitive)?.longOrNull
}
