package mihon.feature.media.hayase

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import mihon.feature.media.core.SharedStep
import mihon.feature.media.core.StreamLane
import mihon.feature.media.core.StreamOffer
import mihon.feature.media.core.SubtitleRef

/**
 * Hayase sources in the source picker. Each installed torrent or web-seed source is a lane named after it, asked with
 * the title's AniList id, titles, episode and quality; its torrent offers join the list like a Stremio `infoHash`
 * stream (so they reach the torrent engine and TorBox's cached check, and are listed only when torrent streaming is
 * on). Subtitle sources add their tracks to every stream of the episode.
 */
class HayaseLanes(private val manager: HayaseSourceManager) {

    /** True when a torrent, web-seed or subtitle source is installed. */
    fun any(): Boolean = manager.installed.value.orEmpty().isNotEmpty()

    /**
     * One lane per stream source; [query] is worked out when the first lane needs it (null: nothing to ask).
     * [movie] asks `movie` instead of `single`.
     */
    fun lanes(keyPrefix: String, movie: Boolean, query: SharedStep<HayaseQuery?>): List<StreamLane> =
        manager.streamSources().map { source ->
            StreamLane(
                key = "hayase:${source.sourceId}|$keyPrefix",
                name = source.name,
                timeoutMs = LANE_TIMEOUT_MS,
                prepare = { query.get() },
            ) {
                val asked = query.get() ?: return@StreamLane StreamOffer.EMPTY
                val streams = source.streams(asked, if (movie) "movie" else "single")
                val (torrents, web) = streams.partition { it.torrent != null }
                StreamOffer(
                    streams = web.map { it.copy(fromExtension = true) },
                    hiddenTorrents = torrents.size,
                    torrents = torrents.map { it.copy(fromExtension = true) },
                )
            }
        }

    /** Every subtitle source's tracks for [query]; a source that fails adds nothing. */
    suspend fun subtitles(query: HayaseQuery): List<SubtitleRef> {
        val sources = manager.subtitleSources()
        if (sources.isEmpty()) return emptyList()
        return coroutineScope {
            sources.map { source ->
                async {
                    try {
                        source.subtitles(query)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        emptyList()
                    }
                }
            }.awaitAll().flatten().distinctBy { it.url }
        }
    }

    /** [offer]'s streams with [tracks] added to each (tracks they already carry are kept once). */
    fun withSubtitles(offer: StreamOffer, tracks: List<SubtitleRef>): StreamOffer {
        if (tracks.isEmpty()) return offer
        fun add(stream: mihon.feature.media.core.MediaStream) =
            stream.copy(subtitles = (stream.subtitles + tracks).distinctBy { it.url })
        return offer.copy(streams = offer.streams.map(::add), torrents = offer.torrents.map(::add))
    }

    private companion object {
        const val LANE_TIMEOUT_MS = 30_000L
    }
}
