package mihon.feature.media.torbox

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout
import mihon.feature.media.core.MediaHttp
import mihon.feature.media.core.MediaHttpResponse

/**
 * TorBox for one API key, with the torrents it found or added this session (hash → torrent). The key travels in the
 * `Authorization` header, except for `requestdl`, which TorBox only accepts as `token=` in the query; transport
 * errors never carry the URL. Its `toString` never shows the key.
 */
class TorBoxClient(
    private val http: MediaHttp,
    key: String,
    private val now: () -> Long = System::currentTimeMillis,
) {
    private val key = key.trim()
    private val lock = Mutex()
    private val known = mutableMapOf<String, TorBoxTorrent>()

    /** The account id of each hash seen this session: asking for one torrent beats listing the account. */
    private val ids = mutableMapOf<String, Long>()
    private class Link(val url: String, val at: Long)
    private val links = mutableMapOf<String, Link>()
    private val inFlight = mutableMapOf<String, CompletableDeferred<String>>()

    override fun toString() = "TorBoxClient"

    private fun auth() = mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")

    private suspend fun send(timeoutMs: Long, call: suspend () -> MediaHttpResponse): String {
        val response = try {
            withTimeout(timeoutMs) { call() }
        } catch (_: TimeoutCancellationException) {
            throw TorBoxException.TimedOut()
        } catch (e: CancellationException) {
            throw e
        } catch (e: TorBoxException) {
            throw e
        } catch (_: Exception) {
            throw TorBoxException.Network()
        }
        TorBoxApi.errorOf(response.status, response.body)?.let { throw it }
        return response.body
    }

    private suspend fun get(url: String) = send(TIMEOUT_MS) { http.get(url, auth()) }

    /** `GET /user/me`: validates the key; the plan for Settings. */
    suspend fun account(): TorBoxAccount = TorBoxApi.account(get(TorBoxApi.userUrl()))

    /** The hashes among [hashes] TorBox has cached (normalised), in one call; none asked when none is valid. */
    suspend fun cached(hashes: Iterable<String>): Set<String> {
        val asked = TorBoxApi.checkCachedHashes(hashes)
        if (asked.isEmpty()) return emptySet()
        val body = send(CHECK_TIMEOUT_MS) {
            http.postJson(TorBoxApi.checkCachedUrl(), TorBoxApi.checkCachedBody(asked), auth())
        }
        return TorBoxApi.cachedHashes(body)
    }

    suspend fun myList(): List<TorBoxTorrent> = TorBoxApi.torrents(get(TorBoxApi.myListUrl()))

    suspend fun torrent(id: Long): TorBoxTorrent? = TorBoxApi.torrents(get(TorBoxApi.torrentUrl(id))).firstOrNull()

    /** Adds a cached torrent to the account (`add_only_if_cached`); its id. */
    suspend fun create(hash: String): Long = TorBoxApi.createdId(
        send(TIMEOUT_MS) { http.postForm(TorBoxApi.createUrl(), TorBoxApi.createForm(hash), auth()) },
    )

    /** The CDN link of one file. */
    suspend fun requestDl(torrentId: Long, fileId: Long): String = TorBoxApi.downloadUrl(
        send(TIMEOUT_MS) {
            http.get(TorBoxApi.requestDlUrl(key, torrentId, fileId), mapOf("Accept" to "application/json"))
        },
    )

    /** The torrent with [hash] in the account: remembered, else found in `mylist`, else added, with its files. */
    suspend fun ensure(hash: String): TorBoxTorrent {
        val wanted = TorBoxApi.normalizeHash(hash) ?: throw TorBoxException.InvalidHash()
        lock.withLock { known[wanted] }?.let { return it }
        val byId = lock.withLock { ids[wanted] }?.let { id ->
            try {
                torrent(id)?.takeIf { it.files.isNotEmpty() }
            } catch (e: TorBoxException.Http) {
                null
            }
        }
        val found = byId ?: TorBoxApi.find(myList(), wanted)
        val torrent = if (found != null && found.files.isNotEmpty()) {
            found
        } else {
            val id = found?.id ?: create(wanted)
            var tries = 0
            var listed: TorBoxTorrent?
            while (true) {
                listed = torrent(id)?.takeIf { it.files.isNotEmpty() }
                if (listed != null) break
                if (++tries >= FILES_RETRIES) throw TorBoxException.NoVideo()
                delay(FILES_WAIT_MS)
            }
            listed!!
        }
        lock.withLock {
            known[wanted] = torrent
            ids[wanted] = torrent.id
        }
        return torrent
    }

    /**
     * The HTTPS link to play for a cached torrent: the torrent in the account, the right file, its link. A link is
     * kept [LINK_TTL_MS] by hash and file, and asks for the same one at the same time share one request.
     */
    suspend fun link(hash: String, fileIdx: Int?, filename: String?, episode: Pair<Int, Int>?): String {
        val wanted = TorBoxApi.normalizeHash(hash) ?: throw TorBoxException.InvalidHash()
        val key = "$wanted|$fileIdx|$filename|$episode"
        val (pending, mine) = lock.withLock {
            links[key]?.takeIf { now() - it.at < LINK_TTL_MS }?.let { return it.url }
            inFlight[key]?.let { it to false } ?: (CompletableDeferred<String>().also { inFlight[key] = it } to true)
        }
        if (!mine) {
            return try {
                pending.await()
            } catch (e: CancellationException) {
                currentCoroutineContext().ensureActive()
                link(hash, fileIdx, filename, episode)
            }
        }
        try {
            val url = fetchLink(hash, fileIdx, filename, episode)
            lock.withLock { links[key] = Link(url, now()) }
            pending.complete(url)
            return url
        } catch (e: Throwable) {
            pending.completeExceptionally(e)
            throw e
        } finally {
            lock.withLock { inFlight.remove(key) }
        }
    }

    /** Forgets [url] (it was refused as expired), so the next [link] for its file asks TorBox again. */
    suspend fun forgetLink(url: String) = lock.withLock { links.values.removeAll { it.url == url } }

    private suspend fun fetchLink(hash: String, fileIdx: Int?, filename: String?, episode: Pair<Int, Int>?): String {
        suspend fun once(): String {
            val torrent = ensure(hash)
            val file = TorBoxApi.pickFile(torrent.files, fileIdx, filename, episode) ?: throw TorBoxException.NoVideo()
            return requestDl(torrent.id, file)
        }
        return try {
            once()
        } catch (e: TorBoxException.Http) {
            if (e.status != 404) throw e
            // Removed from the account since: forget it and add it again once.
            TorBoxApi.normalizeHash(hash)?.let {
                lock.withLock {
                    known.remove(it)
                    ids.remove(it)
                }
            }
            once()
        }
    }

    companion object {
        const val TIMEOUT_MS = 20_000L
        const val LINK_TTL_MS = 15 * 60_000L

        /** The cache check runs while the stream list waits; a slow TorBox just means no TorBox streams this time. */
        const val CHECK_TIMEOUT_MS = 8_000L
        private const val FILES_RETRIES = 3
        private const val FILES_WAIT_MS = 1_500L
    }
}
