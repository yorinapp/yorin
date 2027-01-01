package eu.kanade.tachiyomi.data.track.anilist

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.data.track.anime.SavedEntry
import eu.kanade.tachiyomi.data.track.novel.NovelTrackerApi
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import eu.kanade.tachiyomi.data.track.novel.asMediaTrack
import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import okhttp3.OkHttpClient
import okhttp3.Request
import shiori.domain.novel.model.NovelTrack
import kotlinx.serialization.json.Json as JsonParser

/** AniList's novels on the manga tracker's login: the MANGA type with `format: NOVEL`, over plain GraphQL. */
class AnilistNovelApi(
    private val client: OkHttpClient,
    private val anilist: Anilist,
) : NovelTrackerApi {

    override val trackerId: Long = NovelTrackers.ANILIST
    override val name: String = "AniList"
    override val isLoggedIn: Boolean get() = anilist.isLoggedIn

    private val userId: Int
        get() = anilist.getUsername().toIntOrNull() ?: throw AnimeTrackerAuthException("Not authenticated with AniList")

    override suspend fun search(query: String): List<AnimeSearchResult> =
        AnilistNovelRequests.parseSearch(execute(AnilistNovelRequests.search(query)))

    override suspend fun getEntry(remoteId: Long): AnimeListEntry? =
        AnilistNovelRequests.parseEntry(execute(AnilistNovelRequests.entry(userId, remoteId)))

    override suspend fun save(track: NovelTrack): SavedEntry =
        AnilistAnimeRequests.parseSave(execute(AnilistNovelRequests.save(track)))

    override suspend fun delete(track: NovelTrack) {
        val libraryId = track.libraryId ?: getEntry(track.remoteId)?.libraryId ?: return
        execute(AnilistAnimeRequests.delete(libraryId))
    }

    override suspend fun list(): List<AnimeListEntry> =
        AnilistNovelRequests.parseList(execute(AnilistNovelRequests.list(userId)))

    private suspend fun execute(request: Request): JsonObject = withContext(Dispatchers.IO) {
        client.newCall(request).await().use { response ->
            if (response.code == 401) throw AnimeTrackerAuthException("AniList: login expired")
            val body = response.body.string()
            if (!response.isSuccessful) throw HttpException(response.code)
            val root = JsonParser.parseToJsonElement(body).jsonObject
            (root["data"] as? JsonObject) ?: throw HttpException(response.code)
        }
    }
}

/** The GraphQL documents of the novel tracker, built from the anime ones and kept pure for tests. */
object AnilistNovelRequests {
    private const val NOVEL = AnilistAnimeRequests.NOVEL_FORMAT

    val SEARCH = AnilistAnimeRequests.SEARCH.replace("type: ANIME", "type: MANGA, format: $NOVEL")
    val ENTRY = AnilistAnimeRequests.ENTRY.replace("type: ANIME", "type: MANGA")
    val LIST = AnilistAnimeRequests.MANGA_LIST

    fun search(query: String) = AnilistAnimeRequests.request(SEARCH, buildJsonObject { put("search", query) })

    fun entry(userId: Int, mediaId: Long) = AnilistAnimeRequests.request(
        ENTRY,
        buildJsonObject {
            put("userId", userId)
            put("mediaId", mediaId)
        },
    )

    /** The mutation takes only the media id, so it is the anime one; progress is chapters read. */
    fun save(track: NovelTrack) = AnilistAnimeRequests.save(track.asMediaTrack())

    /** The whole MANGA list; [parseList] keeps the novels. */
    fun list(userId: Int) = AnilistAnimeRequests.mangaList(userId)

    fun parseSearch(data: JsonObject): List<AnimeSearchResult> =
        AnilistAnimeRequests.parseSearch(data).filter { it.format == null || it.format == NOVEL }

    fun parseEntry(data: JsonObject): AnimeListEntry? = AnilistAnimeRequests.parseEntry(data)

    fun parseList(data: JsonObject): List<AnimeListEntry> =
        AnilistAnimeRequests.parseList(data).filter { it.format == NOVEL }
}
