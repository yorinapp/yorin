package mihon.feature.discord

import android.app.Activity
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import mihon.feature.titles.TitleAliasRules
import kotlin.math.abs

/** What the Continue on hooks need of Discord presence: their events, with a gate of its own (no Yorin account). */
interface PresenceSink {
    /** Presence is switched on, so hooks build events at all. */
    val active: Boolean

    /** [slow]: page turns, which settle for 15 s before they are sent. Newest wins. */
    fun update(event: PresenceEvent, slow: Boolean = false)

    /** The player or reader closed (or the episode changed): the profile clears. [reading] only clears reading. */
    fun stop(reading: Boolean)
}

/**
 * Discord presence, the sending side (`docs/discord-presence.md`): decides with [DiscordPresenceRules] what the profile
 * shows and hands it to the [DiscordClient] on change only, at most one every 4 s (Discord allows 5 per 20 s) and page
 * turns every 15 s, with no heartbeat since the timestamps run the clock. A video paused for 10 min leaves the profile,
 * and closing or switching off clears it. Everything runs on [scope], which must be the main looper: the SDK's
 * callbacks are pumped from there.
 */
class DiscordPresence(
    private val preferences: DiscordPreferences,
    private val client: DiscordClient,
    private val scope: CoroutineScope,
    private val covers: CoverLookup = NoCoverLookup,
    private val clock: () -> Long = System::currentTimeMillis,
) : PresenceSink {

    val link: StateFlow<DiscordLink> get() = client.link

    private var started = false
    private var current: PresenceEvent? = null
    private var slow = false
    private var desired: DiscordActivity? = null
    private var sent: DiscordActivity? = null
    private var lastSendAt: Long? = null
    private var holdUntil = 0L
    private var flushJob: Job? = null
    private var pauseJob: Job? = null
    private var callbackJob: Job? = null
    private var stopJob: Job? = null

    /** Covers found this run, by AniList id and by normalised title (null: AniList has no strong match). */
    private val coverCache = HashMap<String, ResolvedCover?>()

    /** The title whose cover lookup has started: once per title shown, not per progress tick. */
    private var lookedUp: String? = null

    init {
        client.onPresenceFailed = { retryAfterMs ->
            scope.launch {
                sent = null
                holdUntil = clock() + maxOf(retryAfterMs, RETRY_MS)
                kick()
            }
        }
    }

    override val active: Boolean get() = preferences.enabled.get() && client.link.value != DiscordLink.Unavailable

    override fun update(event: PresenceEvent, slow: Boolean) {
        if (!active) return
        scope.launch {
            val filled = fromCache(event)
            current = filled
            this@DiscordPresence.slow = slow
            recompute()
            startLookup(filled)
        }
    }

    override fun stop(reading: Boolean) {
        scope.launch {
            val kind = current?.kind ?: return@launch
            if ((kind == PresenceEvent.Kind.MANGA || kind == PresenceEvent.Kind.NOVEL) != reading) return@launch
            current = null
            recompute()
        }
    }

    /** Settings › Discord changed: connect or disconnect, and show the current title under the new rules. */
    fun settingsChanged() {
        scope.launch {
            current = current?.let(::fromCache)
            recompute()
            current?.let(::startLookup)
        }
    }

    /** Settings › Discord opened: learn the connection while presence is on. */
    fun opened() {
        scope.launch { if (preferences.enabled.get()) ensureStarted() }
    }

    fun connect(activity: Activity) {
        scope.launch {
            ensureStarted()
            client.connect(activity)
        }
    }

    fun disconnect() {
        scope.launch { client.disconnect() }
    }

    private fun kindTag(event: PresenceEvent) = when (event.kind) {
        PresenceEvent.Kind.MANGA -> "manga"
        PresenceEvent.Kind.NOVEL -> "novel"
        else -> "anime"
    }

    /** The cache keys of an event: the tracker link when it has one, then the title. */
    private fun coverKeys(event: PresenceEvent): Pair<String?, String> {
        val tag = kindTag(event)
        return event.anilistId?.takeIf { it > 0 }?.let { "id:${if (tag == "anime") "anime" else "manga"}:$it" } to
            "title:$tag:${TitleAliasRules.normalise(event.title)}"
    }

    private fun fromCache(event: PresenceEvent): PresenceEvent {
        if (event.resolvedCover != null) return event
        val (id, title) = coverKeys(event)
        val hit = id?.let { coverCache[it] } ?: coverCache[title] ?: return event
        return event.copy(resolvedCover = hit.url, adult = event.adult || hit.adult)
    }

    private fun wantsCover(event: PresenceEvent, settings: PresenceSettings) = settings.enabled &&
        settings.showTitles && settings.showCovers && event.title.isNotBlank() && event.resolvedCover == null &&
        !(event.cover?.let(DiscordPresenceRules::publicCover) ?: false) && !(settings.hideAdult && event.adult)

    /** Off the hot path: the logo goes out first, and the profile updates when the cover arrives. */
    private fun startLookup(event: PresenceEvent) {
        val (idKey, titleKey) = coverKeys(event)
        if (lookedUp == titleKey || !wantsCover(event, preferences.settings())) return
        lookedUp = titleKey
        scope.launch {
            val manga = event.kind == PresenceEvent.Kind.MANGA || event.kind == PresenceEvent.Kind.NOVEL
            val found = try {
                val byId = event.anilistId?.takeIf { it > 0 }?.let { covers.byId(it, manga) }
                if (byId != null) {
                    coverCache[idKey!!] = byId
                } else {
                    coverCache[titleKey] = covers.search(event.kind, event.title)
                }
                true
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // A network error: tried again the next time the title opens.
                if (lookedUp == titleKey) lookedUp = null
                false
            }
            val now = current
            if (found && now != null && coverKeys(now).second == titleKey) {
                current = fromCache(now)
                recompute()
            }
        }
    }

    private fun recompute() {
        val settings = preferences.settings()
        if (!settings.enabled) {
            shutdown()
            return
        }
        ensureStarted()
        val next = current?.let { DiscordPresenceRules.discordActivity(it, settings, clock()) }
        val paused = next?.smallImage == DiscordPresenceRules.ASSET_PAUSED
        val wasPaused = desired?.smallImage == DiscordPresenceRules.ASSET_PAUSED
        if (!paused) {
            pauseJob?.cancel()
            pauseJob = null
        } else if (!wasPaused || pauseJob == null) {
            pauseJob?.cancel()
            pauseJob = scope.launch {
                delay(PAUSE_LIMIT_MS)
                current = null
                desired = null
                kick()
            }
        }
        desired = next
        kick()
    }

    private fun ensureStarted() {
        stopJob?.cancel()
        stopJob = null
        if (started) return
        started = true
        client.start()
        if (callbackJob?.isActive != true) {
            callbackJob = scope.launch {
                while (isActive) {
                    client.runCallbacks()
                    delay(CALLBACK_MS)
                }
            }
        }
    }

    /** Off: clear the profile at once, give the SDK a moment to send it, then let go. */
    private fun shutdown() {
        flushJob?.cancel()
        pauseJob?.cancel()
        pauseJob = null
        desired = null
        if (!started) return
        started = false
        if (sent != null) client.clearActivity()
        sent = null
        lastSendAt = null
        stopJob = scope.launch {
            delay(SHUTDOWN_MS)
            client.stop()
            callbackJob?.cancel()
            callbackJob = null
        }
    }

    private fun kick() {
        flushJob?.cancel()
        flushJob = null
        if (!started || same(desired, sent)) return
        val gap = if (slow) PAGE_GAP_MS else MIN_GAP_MS
        val wait = maxOf((lastSendAt ?: Long.MIN_VALUE / 2) + gap, holdUntil) - clock()
        flushJob = scope.launch {
            if (wait > 0) delay(wait)
            val activity = desired
            lastSendAt = clock()
            sent = activity
            if (activity == null) client.clearActivity() else client.setActivity(activity)
        }
    }

    /** The same thing on the profile, ignoring the clock drift of the timestamps. */
    private fun same(a: DiscordActivity?, b: DiscordActivity?): Boolean {
        if (a == null || b == null) return a == b
        fun near(x: Long?, y: Long?) = if (x == null || y == null) x == y else abs(x - y) <= DRIFT_MS
        return a.copy(startMs = null, endMs = null) == b.copy(startMs = null, endMs = null) &&
            near(a.startMs, b.startMs) && near(a.endMs, b.endMs)
    }

    companion object {
        /** Discord allows 5 updates per 20 s. */
        const val MIN_GAP_MS = 4_000L
        const val PAGE_GAP_MS = 15_000L
        const val RETRY_MS = 10_000L
        const val PAUSE_LIMIT_MS = 10 * 60_000L
        const val DRIFT_MS = 2_500L
        private const val CALLBACK_MS = 250L
        private const val SHUTDOWN_MS = 600L
    }
}
