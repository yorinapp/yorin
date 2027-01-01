package mihon.feature.habits

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.onStart
import mihon.feature.common.utils.seriesKey
import mihon.feature.queue.BingeQueue
import tachiyomi.data.habits.FinishedRead
import tachiyomi.data.habits.FinishedReadsSource
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.history.interactor.GetNextChapters
import tachiyomi.domain.manga.model.Manga
import java.time.LocalDate
import kotlin.time.toJavaInstant

/** One queued series in today's plan. */
data class PlanSeries(
    val manga: Manga,
    /** Chapters a day, null when the series isn't in today's plan. */
    val count: Int?,
    val done: Int,
    val target: Int,
    /** Nothing left to read and nothing read today: its count leaves today's total. */
    val skipped: Boolean,
    val next: Chapter?,
) {
    val reached: Boolean get() = count != null && !skipped && done >= target
}

/** Today's goal, the number or the plan from the queue, with the streak it feeds. */
data class DaySnapshot(
    val enabled: Boolean,
    val planMode: Boolean,
    val done: Int,
    val target: Int,
    val met: Boolean,
    val streak: ReadingPlan.Streak,
    /** The queue in order, only in plan mode. */
    val series: List<PlanSeries>,
    /** Chapters finished today, newest first. */
    val reads: List<FinishedRead>,
)

/** What the reader shows once a series reaches its count for the day. */
data class PlanNudge(val series: PlanSeries, val next: PlanSeries?, val done: Int, val target: Int)

data class ChapterOutcome(val today: Int, val left: Int?, val goalReached: Boolean, val nudge: PlanNudge?)

@Inject
@SingleIn(AppScope::class)
class ReadingPlanCenter(
    private val preferences: HabitsPreferences,
    private val queue: BingeQueue,
    private val reads: FinishedReadsSource,
    private val getNextChapters: GetNextChapters,
) {

    @OptIn(ExperimentalCoroutinesApi::class)
    fun subscribe(): Flow<DaySnapshot> = merge(
        reads.subscribe().map { },
        preferences.dailyGoalEnabled.changes().map { },
        preferences.dailyGoal.changes().map { },
        preferences.goalMode.changes().map { },
        preferences.metDays.changes().map { },
        queue.changes().map { },
        queue.countsChanges().map { },
        ReadingHabits.currentDay().map { },
    )
        .onStart { emit(Unit) }
        .conflate()
        .mapLatest { snapshot() }

    suspend fun snapshot(): DaySnapshot {
        val zone = ReadingHabits.zone()
        val today = LocalDate.now(zone)
        val allReads = reads.subscribe().first()
        val todays = allReads.filter { it.localDate(zone) == today }.sortedByDescending { it.readAt }
        val enabled = preferences.dailyGoalEnabled.get()
        val planMode = preferences.isPlanMode()
        val series = if (planMode) planSeries(todays) else emptyList()
        val inPlan = series.filter { it.count != null && !it.skipped }
        val done = if (planMode) inPlan.sumOf { it.done } else todays.size
        val target = if (planMode) inPlan.sumOf { it.target } else preferences.dailyGoal.get()
        val met = enabled && target > 0 &&
            if (planMode) inPlan.all { it.done == it.target } else done >= target
        val days = preferences.metDays.get().toMutableSet()
        if (!planMode) {
            val goal = preferences.dailyGoal.get()
            ReadingDays.countByDay(allReads.map { it.readAt.toJavaInstant() }, zone)
                .filterValues { it >= goal }
                .keys
                .mapTo(days) { it.toString() }
        }
        if (met) days += today.toString()
        return DaySnapshot(
            enabled = enabled,
            planMode = planMode,
            done = done,
            target = target,
            met = met,
            streak = ReadingPlan.streak(System.currentTimeMillis(), zone, days),
            series = series,
            reads = todays,
        )
    }

    private suspend fun planSeries(todays: List<FinishedRead>): List<PlanSeries> {
        val counts = queue.counts()
        val manga = queue.resolve(queue.get(), emptyList())
        val entries = mutableListOf<ReadingPlan.Entry>()
        val nextByKey = mutableMapOf<String, List<Chapter>>()
        for (m in manga) {
            val unread = getNextChapters.await(m.id)
            nextByKey[m.seriesKey] = unread
            entries += ReadingPlan.Entry(m.seriesKey, counts[m.seriesKey], unread.size)
        }
        val idToKey = manga.associate { it.id to it.seriesKey }
        val finished = todays.mapNotNull { read ->
            idToKey[read.mangaId]?.let { ReadingPlan.Finished(it, read.chapterId.toString()) }
        }
        val progress = ReadingPlan.planProgress(entries, finished)
        val rows = progress.rows.associateBy { it.series }
        return manga.map { m ->
            val key = m.seriesKey
            val row = rows[key]
            PlanSeries(
                manga = m,
                count = counts[key],
                done = row?.done ?: 0,
                target = row?.target ?: 0,
                skipped = key in progress.skipped,
                next = nextByKey[key]?.firstOrNull(),
            )
        }
    }

    suspend fun afterChapter(manga: Manga): ChapterOutcome {
        val snapshot = snapshot()
        val zone = ReadingHabits.zone()
        val day = LocalDate.now(zone).toString()
        val firstMet = snapshot.met && day !in preferences.metDays.get()
        if (firstMet) preferences.metDays.set(preferences.metDays.get() + day)
        val left = if (snapshot.enabled) (snapshot.target - snapshot.done).coerceAtLeast(0) else null
        val current = snapshot.series.firstOrNull { it.manga.id == manga.id }
        val nudge = current?.takeIf { it.reached && it.done == it.target }?.let { series ->
            val rest = snapshot.series.filter { it.manga.id != manga.id && it.count != null && !it.skipped }
            val next = rest.firstOrNull { it.done < it.target }
            PlanNudge(series, next, snapshot.done, snapshot.target)
        }
        return ChapterOutcome(snapshot.reads.size, left, firstMet, nudge)
    }

    /** The goal is met right now, for the reading lock. */
    suspend fun goalMet(): Boolean = snapshot().met
}
