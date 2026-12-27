package mihon.feature.account.continueon

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import mihon.core.metro.AppCoroutineScope
import mihon.feature.account.AccountPreferences
import mihon.feature.account.YorinAccount
import yorin.account.NowPlayingRecord

/** What the player and reader hooks need of the publisher. */
interface NowPlayingSink {
    /** Signed in, not held back by the beta, setting on. */
    val active: Boolean

    val deviceId: String

    /** Now on the server's clock. */
    fun now(): Long

    fun publish(record: NowPlayingRecord)

    /** A reading position: the first change starts a 15 s wait, later ones replace what will be sent. */
    fun publishReadingLater(record: NowPlayingRecord)
}

/**
 * Continue on, the sending side: this device's one now-playing row (`docs/continue-on.md`). The player and the reader
 * hand over a record when something worth sharing happens; this decides whether to send it and sends it without ever
 * blocking them: one request at a time, the newest record wins, at most one a second (the server allows 60 a minute),
 * and a failed write is dropped silently (the next event retries).
 */
@Inject
@SingleIn(AppScope::class)
class NowPlayingPublisher(
    private val account: YorinAccount,
    private val preferences: AccountPreferences,
    private val watchNext: WatchNextPublisher,
    @AppCoroutineScope private val scope: CoroutineScope,
) : NowPlayingSink {

    private val lock = Any()
    private var pending: NowPlayingRecord? = null
    private var flushing = false
    private var lastSentAt = 0L
    private var epoch = 0
    private var readingJob: Job? = null
    private var laterReading: NowPlayingRecord? = null

    private val cloudActive: Boolean get() = preferences.shareNowPlaying.get() && account.canUseNowPlaying

    override val active: Boolean get() = cloudActive || watchNext.active

    override val deviceId: String get() = account.device.id.lowercase()

    override fun now(): Long = account.serverNow()

    override fun publish(record: NowPlayingRecord) {
        synchronized(lock) {
            preserveOtherTileLocked(record)
            readingJob?.cancel()
            readingJob = null
            laterReading = null
            enqueueLocked(record)
        }
    }

    private fun preserveOtherTileLocked(replacement: NowPlayingRecord) {
        // The cloud has one row per device, but a different title cannot supersede a launcher tile.
        val previous = laterReading ?: return
        if (previous.itemKey != replacement.itemKey && watchNext.active) watchNext.publish(previous)
    }

    private fun enqueueLocked(record: NowPlayingRecord) {
        if (watchNext.active) watchNext.publish(record)
        if (!cloudActive) return
        pending = record
        if (!flushing) {
            flushing = true
            scope.launch { flush() }
        }
    }

    override fun publishReadingLater(record: NowPlayingRecord) {
        if (!active) return
        synchronized(lock) {
            preserveOtherTileLocked(record)
            laterReading = record
            if (readingJob != null) return
            readingJob = scope.launch {
                delay(READING_DEBOUNCE_MS)
                synchronized(lock) {
                    if (isActive) {
                        readingJob = null
                        laterReading?.let(::enqueueLocked)
                        laterReading = null
                    }
                }
            }
        }
    }

    /** Deletes this device's row and drops whatever waits to be sent. */
    fun clear() {
        synchronized(lock) {
            epoch++
            pending = null
            laterReading = null
            readingJob?.cancel()
            readingJob = null
        }
        if (!account.canUseNowPlaying) return
        scope.launch { runCatching { account.nowPlayingClear() } }
    }

    private suspend fun flush() {
        while (true) {
            val wait = synchronized(lock) { MIN_SPACING_MS - (System.currentTimeMillis() - lastSentAt) }
            if (wait > 0) delay(wait)
            val (next, mine) = synchronized(lock) {
                val record = pending
                pending = null
                if (record == null) flushing = false
                record to epoch
            }
            if (next == null) return
            if (!cloudActive) continue
            synchronized(lock) { lastSentAt = System.currentTimeMillis() }
            // A clear that came while this waited must not be undone by the record it replaced.
            if (mine == synchronized(lock) { epoch }) runCatching { account.nowPlayingSet(next) }
        }
    }

    companion object {
        /** A reading position waits this long before it is sent, so paging through a chapter is one write. */
        const val READING_DEBOUNCE_MS = 15_000L

        /** A playing video repeats its record this often, so other devices see it is still running. */
        const val HEARTBEAT_MS = 60_000L
        const val MIN_SPACING_MS = 1_000L
    }
}
