package mihon.feature.habits

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** The Reading plan's pure rules (`contracts/fixtures/reading-plan/README.md`); times are epoch milliseconds. */
object ReadingPlan {

    const val MAX_DAILY_COUNT = 20
    const val RESET_WAIT_MS = 86_400_000L
    const val MODE_NUMBER = "number"
    const val MODE_QUEUE = "queue"

    data class Entry(val series: String, val dailyCount: Int?, val left: Int)

    data class Finished(val series: String, val chapter: String)

    data class Row(val series: String, val done: Int, val target: Int)

    data class Progress(val rows: List<Row>, val skipped: List<String>, val done: Int, val target: Int) {
        val met: Boolean get() = target > 0 && rows.all { it.done == it.target }
    }

    data class Streak(val current: Int, val longest: Int)

    enum class Lock { Open, Locked, Unlocked }

    data class PinReset(val readyAt: Long, val ready: Boolean, val remainingMs: Long)

    /** A stored count as the plan reads it: null when the series isn't in today's plan. */
    fun dailyCount(raw: Int?): Int? = raw?.takeIf { it >= 1 }?.coerceAtMost(MAX_DAILY_COUNT)

    fun planProgress(queue: List<Entry>, finishedToday: List<Finished>): Progress {
        val doneBySeries = finishedToday.groupBy({ it.series }, { it.chapter }).mapValues { it.value.toSet().size }
        val rows = mutableListOf<Row>()
        val skipped = mutableListOf<String>()
        for (entry in queue) {
            val count = dailyCount(entry.dailyCount) ?: continue
            val done = doneBySeries[entry.series] ?: 0
            val target = minOf(count, done + entry.left.coerceAtLeast(0))
            if (target == 0) skipped += entry.series else rows += Row(entry.series, minOf(done, target), target)
        }
        return Progress(rows, skipped, rows.sumOf { it.done }, rows.sumOf { it.target })
    }

    fun localDay(at: Long, zone: ZoneId): String = Instant.ofEpochMilli(at).atZone(zone).toLocalDate().toString()

    fun streak(now: Long, zone: ZoneId, metDays: Collection<String>): Streak {
        val today = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
        val days = metDays.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }
            .filter { it <= today }
            .toSortedSet()
        var current = 0
        var day = if (today in days) today else today.minusDays(1)
        while (day in days) {
            current++
            day = day.minusDays(1)
        }
        var longest = 0
        var run = 0
        var previous: LocalDate? = null
        for (d in days) {
            run = if (previous != null && previous.plusDays(1) == d) run + 1 else 1
            longest = maxOf(longest, run)
            previous = d
        }
        return Streak(current, longest)
    }

    fun lockState(now: Long, lockOn: Boolean, goalMet: Boolean, unlockedUntil: Long?, inChapter: Boolean): Lock = when {
        !lockOn || !goalMet -> Lock.Open
        unlockedUntil != null && now < unlockedUntil -> Lock.Unlocked
        inChapter -> Lock.Open
        else -> Lock.Locked
    }

    /** The start of the next local day: where a PIN unlock ends. */
    fun unlockUntil(now: Long, zone: ZoneId): Long =
        Instant.ofEpochMilli(now).atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()

    fun pinReset(requestedAt: Long, now: Long): PinReset {
        val readyAt = requestedAt + RESET_WAIT_MS
        return PinReset(readyAt, now >= readyAt, (readyAt - now).coerceIn(0, RESET_WAIT_MS))
    }

    fun pinValid(pin: String): Boolean = pin.length in 4..6 && pin.all { it in '0'..'9' }
}
