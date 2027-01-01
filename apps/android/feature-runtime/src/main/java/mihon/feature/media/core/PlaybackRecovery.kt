package mihon.feature.media.core

/*
 * The pieces around [PlaybackPolicy] the player needs (`docs/streaming-reliability.md`, "Playback errors" and
 * "Failover"): the start watchdog's bookkeeping, failover candidates from streams, the stream a link refresh asks
 * for again, and the file hints subtitle add-ons match by. Pure, so plain tests cover them.
 */

/**
 * Watches one start: [PlaybackPolicy.startTimedOut] over buffer samples. Buffer growth restarts the 20 s clock; the
 * [capMs] is hard.
 */
class StartWatchdog(private val startedAt: Long, val capMs: Long) {
    private var lastBufferedMs = 0L
    private var lastGrowthAt = startedAt

    /** True when the start failed: [bufferedMs] is the player's buffered position at [now]. */
    fun timedOut(now: Long, bufferedMs: Long): Boolean {
        if (bufferedMs > lastBufferedMs) {
            lastBufferedMs = bufferedMs
            lastGrowthAt = now
        }
        return PlaybackPolicy.startTimedOut(now - startedAt, now - lastGrowthAt, capMs)
    }

    companion object {
        /** The cap for [stream]: 90 s for MPEG-TS, files of 15 GiB or more and 4K remuxes, else 60 s. */
        fun capFor(stream: MediaStream): Long {
            val text = listOfNotNull(stream.label, stream.detail, stream.file?.filename).joinToString(" ").lowercase()
            return PlaybackPolicy.startCapMs(
                url = stream.url,
                container = null,
                sizeBytes = stream.sizeBytes ?: stream.file?.videoSize,
                height = StreamRanker.qualityHeight(stream.quality),
                remux = "remux" in text,
            )
        }
    }
}

object PlaybackRecovery {
    private val HTTP_MESSAGE = Regex("^HTTP (\\d{3})")

    /**
     * The failure an engine error is: the engine's own kind and status, else "HTTP 403" read from the message, else a
     * permanent failure (nothing says a retry would help).
     */
    fun failureOf(
        message: String,
        kind: PlaybackPolicy.FailureKind?,
        status: Int?,
    ): Pair<PlaybackPolicy.FailureKind, Int?> {
        if (kind != null) return kind to status
        val code = HTTP_MESSAGE.find(message)?.groupValues?.get(1)?.toInt()
        return if (code !=
            null
        ) {
            PlaybackPolicy.FailureKind.HTTP to code
        } else {
            PlaybackPolicy.FailureKind.UNSUPPORTED to null
        }
    }

    /** [stream] as a failover candidate; [provider] is `StreamGroups.provider(stream)`. */
    fun candidate(stream: MediaStream, provider: String?): FailoverCandidates.Candidate {
        val torrent = stream.torrent ?: stream.debrid?.torrent
        return FailoverCandidates.Candidate(
            id = stream.url,
            provider = provider.orEmpty(),
            infoHash = torrent?.infoHash,
            fileIdx = torrent?.fileIdx,
            uncachedDebrid = stream.isUncachedDebrid,
            kind = when {
                stream.torrent != null -> FailoverCandidates.Kind.TORRENT
                stream.fromExtension -> FailoverCandidates.Kind.EXTENSION
                else -> FailoverCandidates.Kind.ADDON
            },
        )
    }

    /**
     * The next stream to try: [FailoverCandidates.next] over [pool] (in rank order), [tried] being the streams tried
     * so far and [failed] the one that just failed. Null when nothing is left.
     */
    fun next(
        failed: MediaStream?,
        pool: List<MediaStream>,
        tried: List<MediaStream>,
        provider: (MediaStream) -> String?,
    ): MediaStream? {
        val byId = pool.associateBy { it.url }
        val failedCandidate = failed?.let { candidate(it, provider(it)) } ?: FailoverCandidates.Candidate("", "")
        val next = FailoverCandidates.next(
            failedCandidate,
            pool.map { candidate(it, provider(it)) },
            tried.map { candidate(it, provider(it)) },
        )
        return next.firstNotNullOfOrNull { byId[it.id] }
    }

    /**
     * The stream of [fresh] (the add-on asked again) that is [failed]: the same torrent file, else the same provider
     * with the same label and quality, else the only one of the provider at that quality. Null when none is.
     */
    fun refreshed(failed: MediaStream, fresh: List<MediaStream>, provider: (MediaStream) -> String?): MediaStream? {
        val torrent = failed.debrid?.torrent ?: failed.torrent
        if (torrent != null) {
            fresh.firstOrNull {
                val other = it.debrid?.torrent ?: it.torrent
                other != null && other.infoHash.equals(torrent.infoHash, true) && other.fileIdx == torrent.fileIdx
            }?.let { return it }
        }
        val samePlace = fresh.filter { provider(it) == provider(failed) && it.quality == failed.quality }
        samePlace.firstOrNull { it.label == failed.label && it.detail == failed.detail }?.let { return it }
        return samePlace.singleOrNull()
    }

    /** The file name in [url]'s path (percent-decoded) when it has an extension; null otherwise. */
    fun filenameOf(url: String): String? {
        if (!url.startsWith("http://", true) && !url.startsWith("https://", true)) return null
        val last = StreamContainer.urlPath(url).substringAfterLast('/')
        val name = try {
            java.net.URLDecoder.decode(last.replace("+", "%2B"), "UTF-8")
        } catch (_: IllegalArgumentException) {
            last
        }
        val ext = name.substringAfterLast('.', "")
        return name.takeIf { ext.length in 2..4 && ext.all { it.isLetterOrDigit() } && name.length > ext.length + 1 }
    }

    /** [hints] with the file name read from [url] when the source gave none. */
    fun withUrlName(hints: VideoFileHints?, url: String): VideoFileHints? {
        if (hints?.filename != null) return hints
        val name = filenameOf(url) ?: return hints
        return (hints ?: VideoFileHints()).copy(filename = name)
    }

    /**
     * Content-Type for a stream's first request: the add-on's `proxyHeaders.response` Content-Type wins over what the
     * host sent (the add-on knows its files; ExoPlayer has no response-rewriting hook, so this is where it counts).
     */
    fun contentType(sent: String?, responseHeaders: Map<String, String>): String? =
        responseHeaders.entries.firstOrNull { it.key.equals("Content-Type", true) }?.value?.takeIf { it.isNotBlank() }
            ?: sent
}

/**
 * The OpenSubtitles file hash: the file size plus the little-endian 64-bit words of its first and last 64 KiB, modulo
 * 2^64, as 16 hex digits. Needs a file of at least 128 KiB.
 */
object OpenSubtitlesHash {
    const val CHUNK = 65_536

    fun compute(size: Long, head: ByteArray, tail: ByteArray): String? {
        if (size < CHUNK * 2L || head.size < CHUNK || tail.size < CHUNK) return null
        var hash = size
        for (chunk in listOf(head, tail)) {
            for (i in 0 until CHUNK step 8) {
                var word = 0L
                for (b in 7 downTo 0) word = (word shl 8) or (chunk[i + b].toLong() and 0xFF)
                hash += word
            }
        }
        return "%016x".format(hash)
    }

    /** The size from a `Content-Range: bytes 0-65535/1234567` header. */
    fun sizeOf(contentRange: String?): Long? = contentRange?.substringAfterLast('/')?.trim()?.toLongOrNull()
}
