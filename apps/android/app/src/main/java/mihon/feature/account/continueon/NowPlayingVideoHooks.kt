package mihon.feature.account.continueon

import eu.kanade.tachiyomi.ui.player.PlaybackEvent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import mihon.feature.media.ui.library.episodeLabel
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaEpisode
import shiori.domain.media.model.MediaKind
import yorin.account.Keys
import yorin.account.NowPlayingRecord
import kotlin.math.abs

/**
 * Publishes what one player session plays (Continue on): on play, pause, seek, episode change and close, and every
 * 60 s while playing. One per session; incognito sessions get none. It only reads the player's callbacks and never
 * waits for the network, so playback is never held up.
 */
class NowPlayingVideoHooks(
    private val sink: NowPlayingSink,
    private val scope: CoroutineScope,
    private val media: Media,
    private val sourceName: String,
    private val lastEpisodeId: Long?,
    private val clock: () -> Long = System::currentTimeMillis,
    private val heartbeatMs: Long = NowPlayingPublisher.HEARTBEAT_MS,
) {
    private var episode: MediaEpisode? = null
    private var state = NowPlayingRecord.State.PAUSED
    private var positionMs = 0L
    private var durationMs = 0L
    private var positionAt = 0L
    private var watchedLast = false
    private var provider: String? = null
    private var beat: Job? = null

    /** Where playback is now: the last report, run on while playing. */
    private fun estimatedMs(): Long {
        if (state != NowPlayingRecord.State.PLAYING) return positionMs
        val running = positionMs + (clock() - positionAt)
        return if (durationMs > 0) minOf(running, durationMs) else running
    }

    fun playback(episode: MediaEpisode, event: PlaybackEvent, positionMs: Long, durationMs: Long) {
        if (this.episode?.id != episode.id) watchedLast = false
        this.episode = episode
        this.positionMs = positionMs
        this.durationMs = durationMs
        positionAt = clock()
        when (event) {
            PlaybackEvent.PLAY -> {
                state = NowPlayingRecord.State.PLAYING
                startBeat()
            }
            PlaybackEvent.PAUSE, PlaybackEvent.CLOSE -> {
                state = NowPlayingRecord.State.PAUSED
                beat?.cancel()
            }
        }
        publish(finishing = event != PlaybackEvent.PLAY)
    }

    /** A progress write: a position further from where playback would be than a few seconds is a seek. */
    fun progress(episode: MediaEpisode, positionMs: Long) {
        val expected = estimatedMs()
        this.episode = episode
        this.positionMs = positionMs
        positionAt = clock()
        if (state == NowPlayingRecord.State.PLAYING && abs(positionMs - expected) > SEEK_JUMP_MS) {
            publish(finishing = false)
        }
    }

    fun watched(episode: MediaEpisode) {
        if (episode.id == lastEpisodeId) watchedLast = true
    }

    /** The add-on or server the playing stream comes from. */
    fun provider(name: String?) {
        provider = name
    }

    fun close() {
        beat?.cancel()
    }

    private fun startBeat() {
        beat?.cancel()
        beat = scope.launch {
            while (isActive) {
                delay(heartbeatMs)
                if (state != NowPlayingRecord.State.PLAYING) return@launch
                publish(finishing = false)
            }
        }
    }

    /** [finishing]: the player paused or closed, so the last episode watched ends the title. */
    private fun publish(finishing: Boolean) {
        if (!sink.active) return
        val episode = episode ?: return
        val unit = unitOf(episode) ?: return
        val finished = finishing && watchedLast && episode.id == lastEpisodeId
        val state = if (finished) NowPlayingRecord.State.FINISHED else state
        sink.publish(
            NowPlayingRecord(
                deviceId = sink.deviceId,
                deviceName = "",
                kind = NowPlayingRecord.Kind.MEDIA,
                itemKey = Keys.media(media.sourceId, media.url),
                unitKey = unit.first,
                position = if (finished) durationMs else estimatedMs(),
                length = durationMs,
                state = state,
                at = sink.now(),
                title = media.title,
                cover = media.thumbnailUrl ?: media.backgroundUrl,
                unitLabel = unit.second,
                source = NowPlayingRecord.Origin(media.sourceId.toString(), sourceName),
                provider = provider?.let { NowPlayingRecord.Origin(it, it) },
            ),
        )
    }

    /** The sync unit key of an episode (`ep:<season>:<number>`, movies `ep:0:1`) and its label ("S1 E4"). */
    private fun unitOf(episode: MediaEpisode): Pair<String, String>? {
        if (media.kind == MediaKind.MOVIE) return Keys.MOVIE_UNIT to ""
        val key = Keys.episode(episode.seasonNumber, episode.episodeNumber) ?: return null
        return key to episodeLabel(episode.seasonNumber, episode.episodeNumber).replace('·', ' ')
    }

    private companion object {
        const val SEEK_JUMP_MS = 3_000L
    }
}
