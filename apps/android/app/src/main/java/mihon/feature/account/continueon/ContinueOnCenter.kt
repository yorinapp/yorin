package mihon.feature.account.continueon

import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.feature.account.AccountPreferences
import mihon.feature.account.YorinAccount
import shiori.data.media.AccountMediaSource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.data.account.AccountMangaSource
import yorin.account.ContinueOn
import yorin.account.ContinueOnCard
import yorin.account.ContinueOnDismissal
import yorin.account.ContinueOnLocalProgress
import yorin.account.Keys
import yorin.account.NowPlayingCodec
import yorin.account.NowPlayingRecord
import yorin.account.RealtimeEvent

/** A card and the name of the device it comes from. */
data class ContinueOnItem(val card: ContinueOnCard, val deviceName: String) {
    val id: String get() = card.deviceId
    val record: NowPlayingRecord get() = card.record
}

/**
 * Continue on, the receiving side: what the account's other devices are playing or reading, as cards. Reads the rows
 * when the app comes to the foreground, listens on Realtime while it stays there and polls every 30 s while the
 * socket is down. Nothing runs in the background. Which cards show is [ContinueOn.pick].
 */
@Inject
@SingleIn(AppScope::class)
class ContinueOnCenter(
    private val account: YorinAccount,
    private val preferences: AccountPreferences,
    private val mangaSource: AccountMangaSource,
    private val mediaSource: AccountMediaSource,
    @AppCoroutineScope private val scope: CoroutineScope,
) {
    private val _items = MutableStateFlow<List<ContinueOnItem>>(emptyList())

    /** The cards to show, newest first, at most three. */
    val items: StateFlow<List<ContinueOnItem>> = _items.asStateFlow()

    private val _revision = MutableStateFlow(0)

    /** Bumped whenever the rows change, so title pages look at their hint again. */
    val revision: StateFlow<Int> = _revision.asStateFlow()

    private val foreground = MutableStateFlow(false)
    private var records = mapOf<String, NowPlayingRecord>()
    private var names = mapOf<String, String>()
    private var socketJoined = false

    init {
        scope.launch(Dispatchers.Main) {
            ProcessLifecycleOwner.get().lifecycle.addObserver(
                object : DefaultLifecycleObserver {
                    override fun onStart(owner: LifecycleOwner) {
                        foreground.value = true
                    }

                    override fun onStop(owner: LifecycleOwner) {
                        foreground.value = false
                    }
                },
            )
        }
        scope.launch {
            combine(
                foreground,
                account.state.map { it.userId to it.held }.distinctUntilChanged(),
                preferences.enabled.changes(),
                preferences.showContinueOn.changes(),
            ) { fg, _, _, show -> listens(fg, account.canUseNowPlaying, show) }
                .distinctUntilChanged()
                .collectLatest { on -> if (on) listen() else reset() }
        }
    }

    /** The server's clock now, for the running time of a playing card. */
    fun now(): Long = account.serverNow()

    private fun reset() {
        records = emptyMap()
        names = emptyMap()
        socketJoined = false
        _items.value = emptyList()
        _revision.value++
    }

    /** Reads once, then listens until the foreground ends or the account is turned off. */
    private suspend fun listen() = coroutineScope {
        refresh()
        val socket = account.nowPlayingSocket()
        if (socket != null) {
            launch { socket.events.collect { handle(it) } }
            socket.start()
        }
        try {
            while (true) {
                delay(POLL_MS)
                if (socketJoined) recompute() else refresh()
            }
        } finally {
            socket?.stop()
            socketJoined = false
        }
    }

    /** Reads every row and the device names. A failure keeps what is shown. */
    suspend fun refresh() {
        if (!account.canUseNowPlaying) return
        try {
            val rows = account.nowPlayingRows()
            val fresh = mutableMapOf<String, NowPlayingRecord>()
            for (row in rows) {
                val record = NowPlayingCodec.record(row, "") ?: continue
                if ((fresh[record.deviceId]?.at ?: -1) < record.at) fresh[record.deviceId] = record
            }
            records = fresh
            names = runCatching { account.devices() }.getOrNull()
                ?.associate { it.id.lowercase() to it.name }
                ?: names
        } catch (e: Exception) {
            logcat(LogPriority.DEBUG, e) { "Continue on: reading now playing failed" }
        }
        recompute()
    }

    private suspend fun handle(event: RealtimeEvent) {
        when (event) {
            is RealtimeEvent.Joined -> {
                socketJoined = event.ok
                // Anything written between the read and the join.
                if (event.ok) refresh()
            }
            RealtimeEvent.Disconnected, RealtimeEvent.ChannelClosed -> socketJoined = false
            is RealtimeEvent.NowPlayingSet -> {
                val record = NowPlayingCodec.record(event.row, "") ?: return
                records = records + (record.deviceId to record)
                if (record.deviceId !in names) {
                    names = runCatching { account.devices() }.getOrNull()
                        ?.associate { it.id.lowercase() to it.name } ?: names
                }
                recompute()
            }
            is RealtimeEvent.NowPlayingClear -> {
                records = records - event.deviceId
                recompute()
            }
            RealtimeEvent.Other -> Unit
        }
    }

    private suspend fun recompute() {
        val named = records.values.map { it.copy(deviceName = names[it.deviceId].orEmpty()) }
        val cards = ContinueOn.pick(
            named,
            account.device.id.lowercase(),
            now(),
            withContext(Dispatchers.IO) { localProgress(named) },
            dismissed(),
        )
        _items.value = cards.map { ContinueOnItem(it, it.record.deviceName) }
        _revision.value++
    }

    /** What this device has of the titles in [records], to hide a card for something already continued here. */
    private suspend fun localProgress(records: List<NowPlayingRecord>): List<ContinueOnLocalProgress> =
        records.mapNotNull { record ->
            runCatching {
                val item = Keys.parseItem(record.itemKey) ?: return@runCatching null
                when (item.owner) {
                    Keys.Owner.MANGA -> mangaProgress(record, item)
                    Keys.Owner.MEDIA -> mediaProgress(record, item)
                    // Continue on does not carry novels yet.
                    Keys.Owner.NOVEL -> null
                }
            }.getOrNull()
        }

    private suspend fun mangaProgress(record: NowPlayingRecord, item: Keys.Item): ContinueOnLocalProgress? {
        val title = mangaSource.title(item.sourceId, item.url) ?: return null
        val chapter = mangaSource.chapters(title.id, listOf(record.unitKey.removePrefix("ch:"))).firstOrNull()
            ?: return null
        return ContinueOnLocalProgress(
            record.itemKey,
            record.unitKey,
            if (chapter.read) Long.MAX_VALUE else chapter.lastPage.toLong(),
            chapter.readAt?.toEpochMilliseconds() ?: 0,
        )
    }

    private suspend fun mediaProgress(record: NowPlayingRecord, item: Keys.Item): ContinueOnLocalProgress? {
        val title = mediaSource.title(item.sourceId, item.url) ?: return null
        val movie = record.unitKey == Keys.MOVIE_UNIT
        val episodes = mediaSource.episodes(listOf(title.id)).filter {
            if (movie) true else Keys.episode(it.season, it.number) == record.unitKey
        }
        val lead = episodes.maxByOrNull { it.lastSeen ?: 0L } ?: return null
        val watched = episodes.any { it.seen }
        return ContinueOnLocalProgress(
            record.itemKey,
            record.unitKey,
            if (watched) Long.MAX_VALUE else lead.positionMs,
            episodes.maxOf { it.lastSeen ?: 0L },
        )
    }

    // Dismissed cards

    private fun dismissed(): Set<ContinueOnDismissal> = preferences.continueOnDismissed.get().mapNotNull {
        val at = it.substringAfter('|').toLongOrNull() ?: return@mapNotNull null
        ContinueOnDismissal(it.substringBefore('|'), at)
    }.toSet()

    /** Hides the card until its device publishes a newer record. */
    fun dismiss(item: ContinueOnItem) {
        val device = item.card.deviceId
        val kept = preferences.continueOnDismissed.get().filterNot { it.startsWith("$device|") }
        preferences.continueOnDismissed.set((kept + "$device|${item.record.at}").takeLast(MAX_DISMISSED).toSet())
        scope.launch { recompute() }
    }

    // What other screens ask

    /** "Watching now · Frieren S1 E4" for a device whose record is playing and recent, else null (Settings). */
    fun playingNow(deviceId: String): NowPlayingRecord? {
        val record = records[deviceId.lowercase()] ?: return null
        return record.takeIf {
            it.state == NowPlayingRecord.State.PLAYING && now() - it.at <= ContinueOn.SILENT_AFTER_MS
        }
    }

    /**
     * The newest record of another device for [itemKey] that still passes the choice rules (not finished, not stale,
     * not already continued here), for the title page's hint. Dismissing a card does not hide it.
     */
    suspend fun hint(itemKey: String): ContinueOnItem? {
        if (!preferences.showContinueOn.get()) return null
        val named = records.values.filter { it.itemKey == itemKey }
            .map { it.copy(deviceName = names[it.deviceId].orEmpty()) }
        if (named.isEmpty()) return null
        val cards = ContinueOn.pick(
            named,
            account.device.id.lowercase(),
            now(),
            withContext(Dispatchers.IO) { localProgress(named) },
            emptySet(),
        )
        return cards.maxByOrNull { it.record.at }
            ?.let { ContinueOnItem(it, it.record.deviceName) }
    }

    companion object {
        const val POLL_MS = 30_000L

        /** Subscribe and poll only in the foreground, with the account usable and "Show what my other devices are playing" on. */
        fun listens(foreground: Boolean, canUseNowPlaying: Boolean, show: Boolean): Boolean =
            foreground && canUseNowPlaying && show
        private const val MAX_DISMISSED = 50
    }
}
