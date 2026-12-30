package eu.kanade.tachiyomi.ui.player

import java.util.concurrent.atomic.AtomicInteger

/**
 * Hands out a ticket per request and tells whether a ticket is still the newest. For work that finishes on another
 * thread and hands its result back later: a coroutine that has already completed can't say it was superseded, a
 * ticket can.
 */
class LatestOnly {
    private val latest = AtomicInteger()

    /** A ticket for a new request; every earlier ticket stops being current. */
    fun begin(): Int = latest.incrementAndGet()

    /** Makes every ticket handed out so far stale. */
    fun cancel() {
        latest.incrementAndGet()
    }

    fun isCurrent(ticket: Int): Boolean = latest.get() == ticket
}
