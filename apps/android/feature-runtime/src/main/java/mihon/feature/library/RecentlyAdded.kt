package mihon.feature.library

import kotlin.time.Duration.Companion.days

/** The "Recently added" row on top of Recents: what joined the library in the last 30 days (`docs/PARITY.md`). */
object RecentlyAdded {

    const val WINDOW_DAYS = 30
    const val MAX_ITEMS = 20

    /**
     * The titles added within the last [WINDOW_DAYS] days of [now] (epoch ms), newest first, at most [MAX_ITEMS].
     * [addedAt] is 0 for a title whose time was never recorded; it is left out. A time slightly ahead of [now]
     * (another device's clock) counts as just added.
     */
    fun <T> pick(items: List<T>, now: Long, addedAt: (T) -> Long): List<T> {
        val since = now - WINDOW_DAYS.days.inWholeMilliseconds
        return items.filter { addedAt(it) > 0 && addedAt(it) >= since }
            .sortedByDescending(addedAt)
            .take(MAX_ITEMS)
    }

    /** Whole days between [addedAt] and [now]; 0 means today. */
    fun daysAgo(addedAt: Long, now: Long): Int =
        ((now - addedAt).coerceAtLeast(0) / 1.days.inWholeMilliseconds).toInt()
}
