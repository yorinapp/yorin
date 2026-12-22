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
import java.time.LocalDate
import kotlin.time.Duration.Companion.seconds

@Immutable
data class HabitsStats(
    val today: LocalDate,
    val reads: List<FinishedRead>,
    val countByDay: Map<LocalDate, Int>,
    val secondsByDay: Map<LocalDate, Long>,
)

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class HabitsStatsViewModel(habits: ReadingHabits) : ViewModel() {

    val state: StateFlow<HabitsStats?> = combine(
        habits.subscribeReads(),
        habits.subscribeReadingSeconds(),
        ReadingHabits.currentDay(),
    ) { reads, seconds, today ->
        val zone = ReadingHabits.zone()
        HabitsStats(
            today = today,
            reads = reads,
            countByDay = reads.groupingBy { it.localDate(zone) }.eachCount(),
            secondsByDay = seconds,
        )
    }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds), null)
}
