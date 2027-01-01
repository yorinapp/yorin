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
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import tachiyomi.data.habits.FinishedRead
import kotlin.time.Duration.Companion.seconds

@Immutable
data class TodayState(
    /** Chapters finished today. */
    val count: Int,
    val done: Int,
    val target: Int,
    /** Days in a row that met the goal. */
    val goalStreak: Int,
    /** The goal counts the queue's plan, so the pill opens it. */
    val planMode: Boolean,
    /** Today's finished chapters, newest first. */
    val reads: List<FinishedRead>,
)

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class TodayViewModel(plan: ReadingPlanCenter) : ViewModel() {

    /** Null while loading and while the daily goal is off: then nothing about habits shows. */
    val state: StateFlow<TodayState?> = plan.subscribe()
        .map { day ->
            day.takeIf { it.enabled }?.let {
                TodayState(
                    count = it.reads.size,
                    done = it.done,
                    target = it.target,
                    goalStreak = it.streak.current,
                    planMode = it.planMode,
                    reads = it.reads,
                )
            }
        }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds), null)
}
