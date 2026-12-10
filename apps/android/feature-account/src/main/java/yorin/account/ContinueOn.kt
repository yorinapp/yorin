package yorin.account

/**
 * One device's now-playing record (`contracts/fixtures/sync/README.md`, "Now playing (Continue on)"): the row's
 * `data` plus its `deviceId` and the device's name.
 */
data class NowPlayingRecord(
    val deviceId: String,
    val deviceName: String,
    val kind: Kind,
    val itemKey: String,
    val unitKey: String,
    /** Media: milliseconds; reading: the 0-based page index. */
    val position: Long,
    /** Media: duration in ms; reading: page count; 0 when unknown. */
    val length: Long,
    val state: State,
    /** When the device wrote it, ms since epoch. */
    val at: Long,
    val title: String? = null,
    val cover: String? = null,
    val unitLabel: String? = null,
    val source: Origin? = null,
    /** Media only: the add-on or server that played it. */
    val provider: Origin? = null,
) {
    enum class Kind(val wire: String) {
        MANGA("manga"),
        MEDIA("media"),
        NOVEL("novel"),
        ;

        companion object {
            fun of(wire: String): Kind? = entries.firstOrNull { it.wire == wire }
        }
    }

    enum class State(val wire: String) {
        PLAYING("playing"),
        PAUSED("paused"),
        FINISHED("finished"),
        ;

        companion object {
            fun of(wire: String): State? = entries.firstOrNull { it.wire == wire }
        }
    }

    data class Origin(val id: String, val name: String)
}

/** This device's progress on a unit, to hide a card for something already continued here. */
data class ContinueOnLocalProgress(val itemKey: String, val unitKey: String, val position: Long, val updatedAt: Long)

/** A dismissed card: hidden until that device publishes a newer record. */
data class ContinueOnDismissal(val deviceId: String, val at: Long)

/** A card; [record]'s state is `PAUSED` when a playing device went silent. */
data class ContinueOnCard(val record: NowPlayingRecord) {
    val deviceId: String get() = record.deviceId
    val isPlaying: Boolean get() = record.state == NowPlayingRecord.State.PLAYING

    /** The position to show at [nowMs] (the running clock for a playing video). */
    fun position(nowMs: Long): Long = ContinueOn.estimatedPosition(record, nowMs)
}

/** The "Continue on" choice rules, the same on every platform (`continueOn` in `logic-cases.json`). */
object ContinueOn {
    /** A playing record without a heartbeat for longer than this counts as paused. */
    const val SILENT_AFTER_MS = 3 * 60 * 1000L

    /** Paused records older than this are not shown. */
    const val STALE_AFTER_MS = 7 * 24 * 60 * 60 * 1000L
    const val MAX_CARDS = 3

    fun pick(
        records: List<NowPlayingRecord>,
        thisDeviceId: String,
        nowMs: Long,
        localProgress: List<ContinueOnLocalProgress>,
        dismissed: Set<ContinueOnDismissal>,
    ): List<ContinueOnCard> {
        val newest = LinkedHashMap<String, NowPlayingRecord>()
        for (record in records) {
            val kept = newest[record.deviceId]
            if (kept == null || record.at > kept.at) newest[record.deviceId] = record
        }
        return newest.values
            .asSequence()
            .filter { it.deviceId != thisDeviceId && it.state != NowPlayingRecord.State.FINISHED }
            .map {
                if (it.state == NowPlayingRecord.State.PLAYING && nowMs - it.at > SILENT_AFTER_MS) {
                    it.copy(state = NowPlayingRecord.State.PAUSED)
                } else {
                    it
                }
            }
            .filterNot { it.state == NowPlayingRecord.State.PAUSED && nowMs - it.at > STALE_AFTER_MS }
            .filterNot { record ->
                localProgress.any {
                    it.itemKey == record.itemKey && it.unitKey == record.unitKey &&
                        it.updatedAt > record.at && it.position >= record.position
                }
            }
            .filterNot { ContinueOnDismissal(it.deviceId, it.at) in dismissed }
            .map(::ContinueOnCard)
            .sortedWith(
                compareBy<ContinueOnCard> { !it.isPlaying }
                    .thenByDescending { it.record.at }
                    .thenBy { it.deviceId },
            )
            .take(MAX_CARDS)
            .toList()
    }

    /**
     * Where the other device is now: a playing video runs on from `at` (capped at its length when known); paused,
     * finished and reading records stay at their position.
     */
    fun estimatedPosition(record: NowPlayingRecord, nowMs: Long): Long {
        if (record.state != NowPlayingRecord.State.PLAYING || record.kind != NowPlayingRecord.Kind.MEDIA) {
            return record.position
        }
        val running = record.position + maxOf(0L, nowMs - record.at)
        return if (record.length > 0) minOf(running, record.length) else running
    }
}
