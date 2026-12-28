package mihon.feature.media.core

/**
 * What the player does when a stream fails, starts slowly or stalls (`docs/streaming-reliability.md`, "Playback
 * errors"; fixture `playback/error-policy.json`; iOS `PlaybackPolicy.swift`). Pure: the player feeds it facts and acts
 * on the answer.
 */
object PlaybackPolicy {
    enum class FailureKind { NETWORK, TIMEOUT, RESET, HTTP, DECODER, UNSUPPORTED }

    enum class Phase { STARTING, PLAYING }

    enum class Action(val wire: String) {
        /** Reopen the same stream at the same position. */
        RETRY("retry"),

        /** Rebuild the engine, then reopen the same stream at the same position. */
        REBUILD("rebuild"),

        /** Open the same stream in the other engine. */
        SWITCH_ENGINE("switchEngine"),

        /** Ask the stream's add-on again for a fresh link, then reopen at the same position. */
        REFRESH_LINK("refreshLink"),

        /** Move on to the next stream. */
        FAILOVER("failover"),
    }

    data class Failure(
        val kind: FailureKind,
        val status: Int? = null,
        val phase: Phase,
        /** Transient retries already made for this stream. */
        val retriesUsed: Int = 0,
        val engineSwitchAvailable: Boolean = false,
        val urlHasExpiringCredentials: Boolean = false,
        /** The link was refreshed from the add-on once already. */
        val linkRefreshed: Boolean = false,
    )

    /** [recordMirrorFailure]: only a failover counts against the stream's host in [MirrorHealth]. */
    data class Decision(val action: Action, val delayMs: Int, val recordMirrorFailure: Boolean)

    enum class StallAction(val wire: String) {
        SEEK_PAST_BUFFER("seekPastBuffer"),
        REBUILD("rebuild"),
        FAILOVER("failover"),
    }

    const val MAX_RETRIES = 2
    const val RETRY_DELAY_MS = 1500
    const val NO_GROWTH_LIMIT_MS = 20_000L
    const val START_CAP_MS = 60_000L
    const val LONG_START_CAP_MS = 90_000L
    const val LARGE_FILE_BYTES = 15L * 1_073_741_824L
    const val STALL_SEEK_AHEAD_MS = 500L

    /**
     * Permanent: decoder and unsupported-format errors, HTTP 4xx but 408 and 429. Transient: network, timeout,
     * reset, 5xx, 408, 429 and an HTTP error without a status.
     */
    fun isPermanent(kind: FailureKind, status: Int?): Boolean = when (kind) {
        FailureKind.DECODER, FailureKind.UNSUPPORTED -> true
        FailureKind.HTTP -> status != null && status in 400..499 && status != 408 && status != 429
        FailureKind.NETWORK, FailureKind.TIMEOUT, FailureKind.RESET -> false
    }

    /** A signed, expiring link: a query parameter named token, sig, signature, expires, exp or X-Amz-* (any case). */
    fun hasExpiringCredentials(url: String): Boolean {
        val beforeFragment = url.substringBefore('#')
        if ('?' !in beforeFragment) return false
        return beforeFragment.substringAfter('?').split('&').any { part ->
            val name = part.substringBefore('=').lowercase()
            name in setOf("token", "sig", "signature", "expires", "exp") || name.startsWith("x-amz-")
        }
    }

    fun decide(failure: Failure): Decision {
        if (!isPermanent(failure.kind, failure.status)) {
            if (failure.retriesUsed < MAX_RETRIES) {
                val action = if (failure.retriesUsed == 0) Action.RETRY else Action.REBUILD
                return Decision(action, RETRY_DELAY_MS, recordMirrorFailure = false)
            }
            return Decision(Action.FAILOVER, 0, recordMirrorFailure = true)
        }
        val status = failure.status.takeIf { failure.kind == FailureKind.HTTP }
        if ((status == 403 || status == 410) && failure.urlHasExpiringCredentials && !failure.linkRefreshed) {
            return Decision(Action.REFRESH_LINK, 0, recordMirrorFailure = false)
        }
        // A 404 or 410 means the file is gone: another engine can't help.
        if (failure.phase == Phase.STARTING && failure.engineSwitchAvailable && status != 404 && status != 410) {
            return Decision(Action.SWITCH_ENGINE, 0, recordMirrorFailure = false)
        }
        return Decision(Action.FAILOVER, 0, recordMirrorFailure = true)
    }

    /** MPEG-TS: the container says so or the URL path ends in `.ts`. */
    fun isMpegTs(url: String, container: String?): Boolean =
        container == "mpegts" || url.substringBefore('#').substringBefore('?').lowercase().endsWith(".ts")

    /** How long a start may take: 90 s for MPEG-TS, files of 15 GiB or more and 4K remuxes, else 60 s. */
    fun startCapMs(url: String, container: String?, sizeBytes: Long?, height: Int?, remux: Boolean): Long {
        val long = isMpegTs(url, container) || (sizeBytes ?: 0) >= LARGE_FILE_BYTES ||
            ((height ?: 0) >= 2160 && remux)
        return if (long) LONG_START_CAP_MS else START_CAP_MS
    }

    /** The start watchdog: fail after 20 s without buffer growth or at the cap. */
    fun startTimedOut(elapsedMs: Long, sinceBufferGrowthMs: Long, capMs: Long): Boolean =
        sinceBufferGrowthMs >= NO_GROWTH_LIMIT_MS || elapsedMs >= capMs

    /**
     * A stall during playback: first seek just past the buffered edge, then rebuild once at the same position, then
     * fail over. The position is null for failover.
     */
    fun stall(stallsHandled: Int, positionMs: Long, bufferedEndMs: Long): Pair<StallAction, Long?> =
        when (stallsHandled) {
            0 -> StallAction.SEEK_PAST_BUFFER to maxOf(positionMs, bufferedEndMs) + STALL_SEEK_AHEAD_MS
            1 -> StallAction.REBUILD to positionMs
            else -> StallAction.FAILOVER to null
        }
}

/**
 * The streams automatic failover tries next (`docs/streaming-reliability.md`, "Failover"; fixture
 * `playback/failover.json`): the failed stream's provider first, then the other providers by kind (extension sources, add-on streams, torrents), each in rank order. Streams already
 * tried, uncached debrid streams and another copy of a torrent file already tried from the same provider are left out.
 */
object FailoverCandidates {
    /** Extension sources first, then add-on streams, torrents last. */
    enum class Kind { EXTENSION, ADDON, TORRENT }

    data class Candidate(
        val id: String,
        val provider: String,
        val infoHash: String? = null,
        val fileIdx: Int? = null,
        val uncachedDebrid: Boolean = false,
        val kind: Kind = Kind.ADDON,
    ) {
        internal val torrentKey: Triple<String, String, Int?>?
            get() = infoHash?.takeIf { it.isNotEmpty() }?.let { Triple(provider, it.lowercase(), fileIdx) }
    }

    /** [candidates] in rank order; [failed] counts as tried. */
    fun next(failed: Candidate, candidates: List<Candidate>, tried: List<Candidate>): List<Candidate> {
        val all = tried + failed
        val ids = all.mapTo(mutableSetOf()) { it.id }
        val keys = all.mapNotNullTo(mutableSetOf()) { it.torrentKey }
        val usable = candidates.filter { c ->
            c.id !in ids && !c.uncachedDebrid && (c.torrentKey?.let { it !in keys } ?: true)
        }
        val (same, others) = usable.partition { it.provider == failed.provider }
        return same + others.sortedBy { it.kind }
    }
}
