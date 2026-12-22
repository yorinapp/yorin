package mihon.feature.queue

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import mihon.feature.common.utils.seriesKey
import mihon.feature.habits.DaySnapshot
import mihon.feature.habits.ReadingPlanCenter
import tachiyomi.domain.manga.model.Manga

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class BingeQueueViewModel(private val queue: BingeQueue, plan: ReadingPlanCenter) : ViewModel() {

    /** Today's plan, in queue order; its series are empty unless the goal is the plan. */
    val plan: StateFlow<DaySnapshot?> = plan.subscribe()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val entries: StateFlow<List<Manga>?> = queue.changes()
        .map { queue.resolve(it, emptyList()) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    fun move(from: Int, to: Int) = queue.move(from, to)

    fun remove(manga: Manga) = queue.remove(manga.seriesKey)

    fun setCount(manga: Manga, count: Int?) = queue.setCount(manga.seriesKey, count)
}
