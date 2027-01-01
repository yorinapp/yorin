package mihon.feature.recaps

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
import mihon.feature.habits.ReadingHabits
import java.time.LocalDate
import kotlin.time.Duration.Companion.seconds

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class RecapsViewModel(habits: ReadingHabits) : ViewModel() {

    val state: StateFlow<Pair<RecapLibrary, LocalDate>?> =
        combine(habits.subscribeReads(), ReadingHabits.currentDay()) { reads, today ->
            RecapLibrary(reads, ReadingHabits.zone()) to today
        }
            .flowOn(Dispatchers.Default)
            .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds), null)
}
