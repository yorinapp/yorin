package eu.kanade.tachiyomi.data.track.novelupdates

import android.content.Context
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
import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request
import shiori.domain.novel.model.NovelTrack
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap

/**
 * Novel Updates (novelupdates.com), a reading list without an api: the login is the site's cookie from a WebView,
 * pages are read and the site's own ajax calls are made like the browser makes them. Only reads and writes what
 * the user asks for (search, bind, a chapter read); never lists or refreshes the whole library.
 *
 * - The reading list (Reading, Completed, Plan to Read, On Hold, Dropped) is the status.
 * - Chapters read live in the entry's notes as `total chapters read: N`; the rest of the notes and the tags are sent
 *   back unchanged.
 * - There is no score and no start or finish date on the site.
 *
 * The protocol follows the open-source Tsundoku app (Apache-2.0, https://github.com/tsundoku-otaku/tsundoku).
 */
class NovelUpdatesApi(
    private val session: WebSession,
    private val transport: WebTransport,
    private val gate: RequestGate = RequestGate(),
) : NovelTrackerApi {

    override val trackerId: Long = NovelTrackers.NOVEL_UPDATES
    override val name: String = NAME
    override val isLoggedIn: Boolean get() = session.isLoggedIn
    override val totalFromNovel: Boolean = true
    override val canImport: Boolean = false

    /** The list each series was last moved to in this run, so a chapter read doesn't move it again. */
    private val movedTo = ConcurrentHashMap<Long, Int>()

    private suspend fun send(build: (Request.Builder) -> Request.Builder): WebReply {
        val cookies = session.secret() ?: throw needsLogin()
        val request = build(
            Request.Builder()
                .header("Cookie", cookies)
                .header("User-Agent", USER_AGENT)
                .header("Referer", "${NovelUpdatesPages.BASE}/")
                .header("Accept-Language", "en-US,en;q=0.7"),
        ).build()
        val reply = gate.run { transport.send(request) }
        if (NovelUpdatesPages.isChallenge(reply.code, reply.body)) throw needsLogin()
        if (reply.code !in 200..299) throw HttpException(reply.code)
        return reply
    }

    private suspend fun get(url: String) = send { it.url(url).get() }

    private fun needsLogin() = AnimeTrackerAuthException("Not authenticated: Log in to Novel Updates again")

    override suspend fun search(query: String): List<AnimeSearchResult> {
        if (query.isBlank()) return emptyList()
        val url = "${NovelUpdatesPages.BASE}/series-finder/".toHttpUrl().newBuilder()
            .addQueryParameter("sf", "1")
            .addQueryParameter("sh", query.trim())
            .addQueryParameter("sort", "sdate")
            .addQueryParameter("order", "desc")
            .build()
        val body = get(url.toString()).body
        val hits = NovelUpdatesPages.parseSearch(body)
        if (hits.isEmpty() && !NovelUpdatesPages.looksLikeSearch(body)) {
            throw IOException("Novel Updates answered with a page this app can't read. Try again later.")
        }
        return hits.map {
            AnimeSearchResult(
                remoteId = it.id,
                title = it.title,
                altTitles = emptyList(),
                cover = it.cover,
                totalEpisodes = 0,
                year = null,
                format = null,
                remoteUrl = it.url,
            )
        }
    }

    private suspend fun listing(id: Long): NovelUpdatesPages.Listing =
        NovelUpdatesPages.parseListing(get("${NovelUpdatesPages.BASE}/series/?p=$id").body)

    private suspend fun notes(id: Long): NovelUpdatesPages.Notes {
        val form = FormBody.Builder().add("action", "wi_notestagsfic").add("strSID", id.toString()).build()
        val body = send { it.url(AJAX).post(form) }.body
        return NovelUpdatesPages.parseNotes(body)
            ?: throw IOException("Novel Updates didn't return your notes in a form this app can read.")
    }

    override suspend fun getEntry(remoteId: Long): AnimeListEntry? {
        val listId = when (val listing = listing(remoteId)) {
            NovelUpdatesPages.Listing.NotListed -> return null
            NovelUpdatesPages.Listing.Unknown -> throw needsLogin()
            is NovelUpdatesPages.Listing.On -> listing.listId
        }
        movedTo[remoteId] = listId
        val progress = NovelUpdatesPages.progressOf(notes(remoteId).notes)
        return AnimeListEntry(
            remoteId = remoteId,
            libraryId = null,
            title = "",
            status = NovelUpdatesPages.statusOfList(listId),
            progress = progress,
            totalEpisodes = 0,
            score = 0.0,
            startDate = 0,
            finishDate = 0,
            updatedAt = System.currentTimeMillis(),
            private = false,
            remoteUrl = "${NovelUpdatesPages.BASE}/?p=$remoteId",
        )
    }

    override suspend fun save(track: NovelTrack): SavedEntry {
        val id = track.remoteId
        val status = AnimeStatus.from(track.status) ?: AnimeStatus.WATCHING
        val list = NovelUpdatesPages.listOfStatus(status)
        if (movedTo[id] != list) {
            get("${NovelUpdatesPages.BASE}/updatelist.php?sid=$id&lid=$list&act=move")
            movedTo[id] = list
        }
        val chapters = track.lastChapterRead.toInt()
        if (chapters >= 1) {
            val current = notes(id)
            if (NovelUpdatesPages.progressOf(current.notes) != chapters) {
                val form = FormBody.Builder()
                    .add("action", "wi_rlnotes")
                    .add("strSID", id.toString())
                    .add("strNotes", NovelUpdatesPages.withProgress(current.notes, chapters))
                    .add("strTags", current.tags)
                    .build()
                send { it.url(AJAX).post(form) }
            }
        }
        return SavedEntry(libraryId = null, updatedAt = System.currentTimeMillis())
    }

    /** The site offers no call this app knows to take a series off the list: only the local link is removed. */
    override suspend fun delete(track: NovelTrack) = Unit

    override suspend fun list(): List<AnimeListEntry> = emptyList()

    companion object {
        const val NAME = "Novel Updates"
        const val LOGIN_URL = "${NovelUpdatesPages.BASE}/login"
        private const val AJAX = "${NovelUpdatesPages.BASE}/wp-admin/admin-ajax.php"
        const val USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:141.0) Gecko/20100101 Firefox/141.0"
    }
}

/** Novel Updates as the app holds it: the login and the novel tracker api on it. */
@Inject
@SingleIn(AppScope::class)
class NovelUpdatesTracker(context: Context, network: NetworkHelper) {
    val account = WebLoginAccount(context, "novelupdates_account")
    val api = NovelUpdatesApi(account, OkHttpWebTransport(network.client))
}
