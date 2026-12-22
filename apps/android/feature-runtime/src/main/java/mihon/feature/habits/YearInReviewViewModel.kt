package mihon.feature.habits

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.stateIn
import tachiyomi.data.habits.FinishedRead
import java.time.ZoneId
import kotlin.time.Duration.Companion.seconds

@Immutable
data class YearSummary(
    val year: Int,
    val chapters: Int,
    val readMillis: Long,
    val daysRead: Int,
    val longestStreak: Int,
    /** Series titles with their finished chapters, most first. */
    val topSeries: List<Pair<String, Int>>,
) {
    companion object {
        fun of(reads: List<FinishedRead>, year: Int, zone: ZoneId): YearSummary {
            val inYear = reads.filter { it.localDate(zone).year == year }
            val days = inYear.mapTo(mutableSetOf()) { it.localDate(zone) }
            return YearSummary(
                year = year,
                chapters = inYear.size,
                readMillis = inYear.sumOf { it.readDurationMs },
                daysRead = days.size,
                longestStreak = ReadingDays.longestStreak(days),
                topSeries = inYear.groupBy { it.mangaId }.values
                    .sortedByDescending { it.size }
                    .take(5)
                    .map { it.first().mangaTitle to it.size },
            )
        }
    }
}

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class YearInReviewViewModel(habits: ReadingHabits) : ViewModel() {

    val state: StateFlow<YearSummary?> = combine(habits.subscribeReads(), ReadingHabits.currentDay()) { reads, today ->
        YearSummary.of(reads, today.year, ReadingHabits.zone())
    }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds), null)
}
