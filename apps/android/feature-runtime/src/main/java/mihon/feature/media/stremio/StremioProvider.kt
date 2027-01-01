package mihon.feature.media.stremio

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull
import mihon.feature.media.cloudstream.CloudStreamAddonSync
import mihon.feature.media.cloudstream.CloudStreamChoice
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.SharedStep
import mihon.feature.media.core.StreamLane
import mihon.feature.media.core.StreamLanes
import mihon.feature.media.core.StreamOffer
import mihon.feature.media.core.SubtitleRef
import mihon.feature.media.core.VideoFileHints
import mihon.feature.media.runtime.MediaDetail
import mihon.feature.media.runtime.MediaEpisode
import mihon.feature.media.runtime.MediaOptions
import mihon.feature.media.runtime.MediaProvider
import mihon.feature.media.runtime.MediaSourceInfo
import java.io.IOException
import java.net.ConnectException

/** No installed add-on serves show info for this kind of id. */
class StremioNoMetaException(val type: String, val id: String) : IOException("No add-on has info for $type/$id")

/**
 * Stremio add-ons as one media source (`MediaSources.STREMIO_ID`): show info from the first meta add-on that answers
 * (Cinemeta by default), streams from every enabled stream add-on that answers, asked in parallel and listed in the
 * user's add-on order, and subtitles from every subtitle add-on.
 */
class StremioProvider(
    private val addons: StremioAddonManager,
    private val client: StremioClient,
    private val streamTimeoutMs: Long = StreamLanes.TIMEOUT_MS,
    private val subtitleTimeoutMs: Long = 12_000,
    /** The CloudStream companion is installed and still starting (it hasn't answered its handshake yet). */
    private val engineStarting: () -> Boolean = { false },
    private val engineRetryMs: Long = ENGINE_RETRY_MS,
) : MediaProvider {

    override val name: String get() = StremioLibrary.sourceInfo.name
    override val info: MediaSourceInfo get() = StremioLibrary.sourceInfo

    /** Add-ons served by the Yorin engine (the phone's CloudStream add-on, a Yorin Server) may collect for a minute. */
    internal fun laneTimeoutMs(addon: InstalledAddon) =
        if (addon.managed) maxOf(streamTimeoutMs, ENGINE_LANE_TIMEOUT_MS) else streamTimeoutMs

    private val metas = object : LinkedHashMap<String, StremioMeta>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, StremioMeta>?) = size > 30
    }

    /** The meta behind a library url `type/id`, trying meta add-ons in order. */
    suspend fun meta(url: String): StremioMeta {
        synchronized(metas) { metas[url] }?.let { return it }
        val ref = StremioRef.parse(url) ?: throw StremioNoMetaException("", url)
        val candidates = StremioSelection.answering(addons.enabled(), "meta", ref.type, ref.id)
        var failure: Exception? = null
        for (addon in candidates) {
            try {
                val meta = client.meta(addon.url, ref.type, ref.id)
                addons.record(addon, null)
                if (meta != null) return meta.also { synchronized(metas) { metas[url] = it } }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                addons.record(addon, e)
                failure = e
            }
        }
        throw failure ?: StremioNoMetaException(ref.type, ref.id)
    }

    override suspend fun getDetail(url: String, options: MediaOptions): MediaDetail = StremioLibrary.detail(meta(url))

    override suspend fun episodesOf(url: String, options: MediaOptions): List<MediaEpisode> = emptyList()

    override suspend fun getVideoSources(episodeUrl: String, options: MediaOptions): List<MediaStream> =
        offer(episodeUrl, options).streams

    override suspend fun offer(episodeUrl: String, options: MediaOptions): StreamOffer {
        val ref = StremioRef.parse(episodeUrl) ?: return StreamOffer.EMPTY
        return offer(listOf(ref))
    }

    /**
     * Streams for the first of [refs] each add-on answers (one request per add-on), in add-on order; [only] narrows
     * the add-ons asked (anime: those on for anime). A slow or failing add-on adds nothing.
     */
    suspend fun offer(
        refs: List<StremioRef>,
        only: ((InstalledAddon) -> Boolean)? = null,
    ): StreamOffer = coroutineScope {
        val asked = addons.enabled().filter { it.manifest.has("stream") && only?.invoke(it) != false }
        val requests = asked.mapNotNull { addon ->
            refs.filter { addon.manifest.answers("stream", it.type, it.id) }.takeIf { it.isNotEmpty() }
                ?.let { addon to it }
        }
        requests.map { (addon, usable) ->
            async {
                try {
                    val streams = withTimeoutOrNull(laneTimeoutMs(addon)) {
                        var found = emptyList<StremioStream>()
                        for (ref in usable) {
                            found = client.streams(addon.url, ref.type, ref.id)
                            if (found.isNotEmpty()) break
                        }
                        found
                    } ?: throw IOException("${addon.name} took too long")
                    addons.record(addon, null)
                    StremioStreams.offer(addon.name, streams)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    addons.record(addon, e)
                    StreamOffer.EMPTY
                }
            }
        }.awaitAll().fold(StreamOffer.EMPTY, StreamOffer::plus)
    }

    /**
     * [addon]'s streams for [ref]. Right after the app starts the CloudStream companion may not accept connections
     * yet: an engine add-on refused while it is starting is asked again every [engineRetryMs] (the lane's own timeout
     * ends the wait), with its address read again since the companion's port changes on every start.
     */
    internal suspend fun streamsAnswer(addon: InstalledAddon, ref: StremioRef): Pair<List<StremioStream>, Boolean> {
        var current = addon
        while (true) {
            try {
                return client.streamsAnswer(current.url, ref.type, ref.id)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val refused = e is ConnectException || current.paused || e.cause is ConnectException
                if (!addon.key.startsWith(CloudStreamAddonSync.SCHEME) || !refused || !engineStarting()) throw e
                delay(engineRetryMs)
                current = addons.enabled().firstOrNull { it.key == addon.key } ?: current
            }
        }
    }

    /**
     * [addon]'s streams for the first of [refs] it answers that has any: an anime id the add-on knows nothing about
     * gives none, and the next id is asked (`docs/streaming-reliability.md`, "Plan" 2).
     */
    internal suspend fun streamsForRefs(
        addon: InstalledAddon,
        refs: List<StremioRef>,
    ): Pair<List<StremioStream>, Boolean>? {
        var last: Pair<List<StremioStream>, Boolean>? = null
        for (ref in refs.filter { addon.manifest.answers("stream", it.type, it.id) }) {
            val answer = streamsAnswer(addon, ref)
            if (answer.first.isNotEmpty()) return answer
            last = answer
        }
        return last
    }

    /**
     * One lane per add-on that answers one of [refs] (asked for the first it answers), in add-on order; [only] narrows
     * the add-ons asked and [could] drops those that answer none of the ids [refs] can hold. [refs] may be worked out
     * later: the lanes show at once and wait for them.
     */
    suspend fun lanes(
        refs: SharedStep<List<StremioRef>>,
        keyPrefix: String,
        only: ((InstalledAddon) -> Boolean)? = null,
        could: (InstalledAddon) -> Boolean = { true },
    ): List<StreamLane> = addons.enabled()
        .filter { it.manifest.has("stream") && only?.invoke(it) != false && could(it) }
        .map { addon ->
            StreamLane(
                key = "addon:${addon.url}|$keyPrefix",
                name = addon.name,
                timeoutMs = laneTimeoutMs(addon),
                prepare = { refs.get() },
            ) {
                try {
                    val (streams, partial) = streamsForRefs(addon, refs.get()) ?: return@StreamLane StreamOffer.EMPTY
                    addons.record(addon, null)
                    StremioStreams.offer(addon.name, streams).copy(partial = partial).let {
                        if (addon.managed) it.fromExtension() else it
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    addons.record(addon, e)
                    throw e
                }
            }
        }

    /**
     * Lanes for a library url (`type/id`). [chosen] (an add-on key: the CloudStream extension "Watching from" moved
     * the anime to) is asked first, even when its manifest doesn't claim the id.
     */
    suspend fun lanes(episodeUrl: String, chosen: String? = null, origin: String? = null): List<StreamLane> {
        val ref = StremioRef.parse(episodeUrl) ?: return emptyList()
        val enabled = addons.enabled()
        val pick = chosen?.let { key ->
            enabled.firstOrNull { it.key == key && !it.unavailable && it.manifest.has("stream") }
        }
        val answering = enabled.filter { it.manifest.answers("stream", ref.type, ref.id) }
        val pool = if (pick == null || answering.any { it.key == pick.key }) answering else answering + pick
        // The source the title was opened from comes first, whatever the add-on order is.
        val first = pick?.key ?: CloudStreamChoice.origin(pool.map { it.key }, origin, ref.id)
        val order = CloudStreamChoice.ordered(pool.map { it.key }, first)
        return order.mapNotNull { key -> pool.firstOrNull { it.key == key } }.map { addon ->
            StreamLane(key = "addon:${addon.url}|${ref.url}", name = addon.name, timeoutMs = laneTimeoutMs(addon)) {
                try {
                    val (streams, partial) = streamsAnswer(addon, ref)
                    addons.record(addon, null)
                    StremioStreams.offer(addon.name, streams).copy(partial = partial).let {
                        if (addon.managed) it.fromExtension() else it
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    addons.record(addon, e)
                    throw e
                }
            }
        }
    }

    /** Enabled add-ons, in the user's order. */
    suspend fun enabledAddons(): List<InstalledAddon> = addons.enabled()

    /** Enabled stream add-ons, in the user's order. */
    suspend fun streamAddons(): List<InstalledAddon> = addons.enabled().filter { it.manifest.has("stream") }

    /** Whether any enabled add-on would answer stream requests for one of [refs]. */
    suspend fun hasStreams(refs: List<StremioRef>): Boolean = addons.enabled().any { addon ->
        refs.any { addon.manifest.answers("stream", it.type, it.id) }
    }

    /** Subtitles from every subtitle add-on that answers, merged; [file] helps them match the release. */
    suspend fun subtitles(type: String, videoId: String, file: VideoFileHints?): List<SubtitleRef> = coroutineScope {
        val sources = StremioSelection.answering(addons.enabled(), "subtitles", type, videoId)
        val lists = sources.map { addon ->
            async {
                try {
                    withTimeoutOrNull(subtitleTimeoutMs) { client.subtitles(addon.url, type, videoId, file) }
                        .orEmpty().also { addons.record(addon, null) }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    addons.record(addon, e)
                    emptyList()
                }
            }
        }.awaitAll()
        StremioStreams.subtitleRefs(lists.flatten())
    }

    /** OpenSubtitles-style lookup by IMDb id, as the player asks for it. */
    suspend fun subtitles(imdbId: String, season: Int?, episode: Int?, file: VideoFileHints?): List<SubtitleRef> =
        if (season != null && episode != null) {
            subtitles("series", "$imdbId:$season:$episode", file)
        } else {
            subtitles("movie", imdbId, file)
        }

    suspend fun catalog(
        addon: InstalledAddon,
        catalog: StremioCatalog,
        extra: List<Pair<String, String>> = emptyList(),
    ): List<StremioMetaPreview> = try {
        client.catalog(addon.url, catalog, extra).also { addons.record(addon, null) }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        addons.record(addon, e)
        throw e
    }

    /**
     * Every searchable catalog's results for [query], in add-on order; failing catalogs are left out. [only] narrows
     * the add-ons asked.
     */
    suspend fun search(
        query: String,
        only: ((InstalledAddon) -> Boolean)? = null,
    ): List<Pair<StremioSearchSection, List<StremioMetaPreview>>> = coroutineScope {
        StremioSelection.searchCatalogs(addons.enabled().filter { only?.invoke(it) != false }).map { (addon, catalog) ->
            async {
                val items = runCatching { catalog(addon, catalog, listOf("search" to query)) }.getOrNull().orEmpty()
                StremioSearchSection(addon, catalog) to items
            }
        }.awaitAll().filter { it.second.isNotEmpty() }
    }
}

/** How long a lane for an add-on served by the Yorin engine waits: all-in-one extensions check dozens of sites. */
const val ENGINE_LANE_TIMEOUT_MS = 60_000L

/** How often an engine add-on that refuses connections while the companion starts is asked again. */
const val ENGINE_RETRY_MS = 1_000L

/** One catalog's results in Search. */
data class StremioSearchSection(val addon: InstalledAddon, val catalog: StremioCatalog)
