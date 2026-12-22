package eu.kanade.tachiyomi.data.track.novellist

import android.content.Context
import android.webkit.CookieManager
import androidx.core.content.edit
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.data.track.anime.SavedEntry
import eu.kanade.tachiyomi.data.track.novel.NovelTrackerApi
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import eu.kanade.tachiyomi.data.track.novel.OkHttpWebTransport
import eu.kanade.tachiyomi.data.track.novel.RequestGate
import eu.kanade.tachiyomi.data.track.novel.WebLoginAccount
import eu.kanade.tachiyomi.data.track.novel.WebReply
import eu.kanade.tachiyomi.data.track.novel.WebSession
import eu.kanade.tachiyomi.data.track.novel.WebTransport
import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import shiori.domain.novel.model.NovelTrack
import java.io.IOException

/** Remembers the uuid behind a track's numeric remote id (the track row's `remoteUrl` carries it too). */
interface NovelListIds {
    fun get(remoteId: Long): String?
    fun put(remoteId: Long, uuid: String)
}

/**
 * NovelList (novellist.co): its web app's own api, with the JWT the login page leaves in the `novellist` cookie. Reads
 * and writes the user's reading-list entry of one novel (status, chapters, rating 1-10) only when the user binds or
 * reads a chapter; never lists or refreshes the library.
 *
 * Novels are uuids, the track row holds a `Long`: the remote id is the first 60 bits of the uuid and the full uuid
 * rides in the url after `#` (`https://www.novellist.co/novels/<slug>#<uuid>`).
 *
 * The protocol follows the open-source Tsundoku app (Apache-2.0, https://github.com/tsundoku-otaku/tsundoku).
 */
class NovelListApi(
    private val session: WebSession,
    private val transport: WebTransport,
    private val ids: NovelListIds,
    /** The WebView's cookies for novellist.co, to pick up a renewed session without a new login. */
    private val cookies: () -> String? = { null },
    private val gate: RequestGate = RequestGate(),
) : NovelTrackerApi {

    override val trackerId: Long = NovelTrackers.NOVELLIST
    override val name: String = NAME
    override val isLoggedIn: Boolean get() = session.isLoggedIn
    override val totalFromNovel: Boolean = true
    override val canImport: Boolean = false

    private fun needsLogin() = AnimeTrackerAuthException("Not authenticated: Log in to NovelList again")

    /** The token to send: the stored one, or a newer one from the WebView's cookies when it has run out. */
    private fun token(): String {
        val stored = session.secret() ?: throw needsLogin()
        if (!NovelListAuth.isExpired(stored)) return stored
        return renewed(stored) ?: throw needsLogin()
    }

    private fun renewed(old: String): String? {
        val fresh = NovelListAuth.tokenFromCookies(cookies()) ?: return null
        if (fresh == old || NovelListAuth.isExpired(fresh)) return null
        session.save(fresh)
        return fresh
    }

    private fun request(url: String, token: String?): Request.Builder = Request.Builder().url(url)
        .header("Accept", "application/json")
        .header("Origin", SITE)
        .header("Referer", "$SITE/")
        .apply { if (token != null) header("Authorization", "Bearer $token") }

    private fun json(body: JsonObject) = body.toString().toRequestBody("application/json".toMediaType())

    /** One call with the login; a refused token is renewed from the cookies once, else the user logs in again. */
    private suspend fun authed(build: (Request.Builder) -> Request.Builder, path: String): WebReply {
        var token = token()
        var reply = gate.run { transport.send(build(request("$API$path", token)).build()) }
        if (reply.code == 401 || reply.code == 403) {
            token = renewed(token) ?: throw needsLogin()
            reply = gate.run { transport.send(build(request("$API$path", token)).build()) }
            if (reply.code == 401 || reply.code == 403) throw needsLogin()
        }
        return reply
    }

    override suspend fun search(query: String): List<AnimeSearchResult> {
        if (query.isBlank()) return emptyList()
        val body = buildJsonObject {
            put("page", 1)
            put("sort_order", "MOST_TRENDING")
            put("title_search_query", query.trim())
            put("language", "UNKNOWN")
            putJsonArray("label_ids") {}
            putJsonArray("excluded_label_ids") {}
        }
        val reply = gate.run {
            transport.send(request("$API/api/novels/filter", null).post(json(body)).build())
        }
        if (reply.code !in 200..299) throw HttpException(reply.code)
        return NovelListPages.parseSearch(reply.body).onEach { ids.put(it.remoteId, it.uuid) }.map {
            AnimeSearchResult(
                remoteId = it.remoteId,
                title = it.title,
                altTitles = it.altTitles,
                cover = it.cover,
                totalEpisodes = 0,
                year = null,
                format = null,
                remoteUrl = it.url,
            )
        }
    }

    override suspend fun getEntry(remoteId: Long): AnimeListEntry? {
        val uuid = ids.get(remoteId) ?: return null
        val reply = authed({ it.get() }, "/api/users/current/reading-list/$uuid")
        if (reply.code == 404) return null
        if (reply.code !in 200..299) throw HttpException(reply.code)
        val entry = NovelListPages.parseEntry(reply.body)
            ?: throw IOException("NovelList answered in a form this app can't read.")
        return AnimeListEntry(
            remoteId = remoteId,
            libraryId = null,
            title = "",
            status = entry.status,
            progress = entry.chapters,
            totalEpisodes = 0,
            score = entry.rating.toDouble(),
            startDate = 0,
            finishDate = 0,
            updatedAt = System.currentTimeMillis(),
            private = false,
            remoteUrl = "",
        )
    }

    override suspend fun save(track: NovelTrack): SavedEntry {
        val uuid = NovelListPages.uuidOfUrl(track.remoteUrl) ?: ids.get(track.remoteId)
            ?: throw IOException("NovelList: pick this novel again to link it.")
        ids.put(track.remoteId, uuid)
        val status = AnimeStatus.from(track.status) ?: AnimeStatus.WATCHING
        val body = NovelListPages.updateBody(status, track.lastChapterRead.toInt(), track.score.toInt())
        val reply = authed({ it.put(json(body)) }, "/api/users/current/reading-list/$uuid")
        if (reply.code == 422) throw IOException("NovelList didn't accept this update (status ${reply.code}).")
        if (reply.code !in 200..299) throw HttpException(reply.code)
        return SavedEntry(libraryId = null, updatedAt = System.currentTimeMillis())
    }

    /** No removal call is known for the web app's api: only the local link is removed. */
    override suspend fun delete(track: NovelTrack) = Unit

    override suspend fun list(): List<AnimeListEntry> = emptyList()

    companion object {
        const val NAME = "NovelList"
        const val SITE = "https://www.novellist.co"
        const val LOGIN_URL = "$SITE/login"
        const val API = "https://novellist-be-960019704910.asia-east1.run.app"
    }
}

/** NovelList's answers and bodies. */
object NovelListPages {
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
    }

    data class Hit(
        val remoteId: Long,
        val uuid: String,
        val title: String,
        val altTitles: List<String>,
        val cover: String?,
        val url: String,
    )

    data class Entry(val status: AnimeStatus, val chapters: Int, val rating: Int)

    /** A stable positive number from a uuid: its first 60 bits. */
    fun remoteIdOf(uuid: String): Long {
        val hex = uuid.filter { it.isLetterOrDigit() }.take(15)
        return hex.toLongOrNull(16) ?: (uuid.hashCode().toLong() and 0x7fffffffL)
    }

    /** The uuid after `#` in a track's url. */
    fun uuidOfUrl(url: String): String? = url.substringAfter('#', "").takeIf { it.isNotBlank() }

    private fun JsonObject.text(key: String): String? =
        (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.takeIf { it.isNotBlank() }

    /** The results of `/api/novels/filter`: an array, or an object holding one; a result without an id is dropped. */
    fun parseSearch(body: String): List<Hit> {
        val root = runCatching { json.parseToJsonElement(body) }.getOrNull() ?: return emptyList()
        val array: JsonArray = when (root) {
            is JsonArray -> root
            is JsonObject -> listOf("novels", "results", "data", "items").firstNotNullOfOrNull {
                root[it] as? JsonArray
            }
                ?: return emptyList()
            else -> return emptyList()
        }
        return array.mapNotNull { element ->
            val obj = (element as? JsonObject) ?: return@mapNotNull null
            val uuid = obj.text("id") ?: return@mapNotNull null
            val titles = listOfNotNull(obj.text("english_title"), obj.text("raw_title"), obj.text("title"))
            val title = titles.firstOrNull() ?: return@mapNotNull null
            val slug = obj.text("slug") ?: uuid
            Hit(
                remoteId = remoteIdOf(uuid),
                uuid = uuid,
                title = title,
                altTitles = titles.drop(1),
                cover = obj.text("cover_image_link") ?: obj.text("image_url"),
                url = "${NovelListApi.SITE}/novels/$slug#$uuid",
            )
        }
    }

    fun statusOfApi(status: String?): AnimeStatus = when (status?.uppercase()) {
        "IN_PROGRESS", "READING" -> AnimeStatus.WATCHING
        "COMPLETED" -> AnimeStatus.COMPLETED
        "PLANNED", "PLAN_TO_READ" -> AnimeStatus.PLAN_TO_WATCH
        "DROPPED" -> AnimeStatus.DROPPED
        "ON_HOLD", "PAUSED" -> AnimeStatus.ON_HOLD
        else -> AnimeStatus.WATCHING
    }

    /** NovelList has no On hold that is known to be accepted: it is kept as Planned. */
    fun apiOfStatus(status: AnimeStatus): String = when (status) {
        AnimeStatus.WATCHING, AnimeStatus.REWATCHING -> "IN_PROGRESS"
        AnimeStatus.COMPLETED -> "COMPLETED"
        AnimeStatus.PLAN_TO_WATCH, AnimeStatus.ON_HOLD -> "PLANNED"
        AnimeStatus.DROPPED -> "DROPPED"
    }

    /** The user's entry: null when the answer has no status (the novel isn't on their list) or isn't an object. */
    fun parseEntry(body: String): Entry? {
        val obj = runCatching { json.parseToJsonElement(body) as? JsonObject }.getOrNull() ?: return null
        val status = obj.text("status") ?: return null
        fun number(key: String): Int = (obj[key] as? JsonPrimitive)
            ?.let { it.intOrNull ?: it.contentOrNull?.toDoubleOrNull()?.toInt() } ?: 0
        return Entry(statusOfApi(status), number("chapter_count").coerceAtLeast(0), number("rating").coerceIn(0, 10))
    }

    /** The PUT body; the rating is left out below 1, which the api answers with a 422. */
    fun updateBody(status: AnimeStatus, chapters: Int, rating: Int): JsonObject = buildJsonObject {
        put("status", apiOfStatus(status))
        put("chapter_count", chapters.coerceAtLeast(0))
        if (rating >= 1) put("rating", rating.coerceAtMost(10))
    }
}

/** The uuids behind remote ids, kept in the app's preferences (nothing secret). */
class NovelListIdStore(context: Context) : NovelListIds {
    private val store = context.getSharedPreferences("novellist_ids", Context.MODE_PRIVATE)

    override fun get(remoteId: Long): String? = store.getString(remoteId.toString(), null)

    override fun put(remoteId: Long, uuid: String) {
        if (store.getString(remoteId.toString(), null) == uuid) return
        store.edit { putString(remoteId.toString(), uuid) }
    }
}

/** NovelList as the app holds it: the login and the novel tracker api on it. */
@Inject
@SingleIn(AppScope::class)
class NovelListTracker(context: Context, network: NetworkHelper) {
    val account = WebLoginAccount(context, "novellist_account")
    val api = NovelListApi(
        session = account,
        transport = OkHttpWebTransport(network.client),
        ids = NovelListIdStore(context),
        cookies = { runCatching { CookieManager.getInstance().getCookie(NovelListApi.SITE) }.getOrNull() },
    )
}
