package mihon.feature.friends.ui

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
import mihon.feature.friends.data.FriendsPreferences
import mihon.feature.friends.data.LocalReads
import mihon.feature.friends.domain.ReadingStreakStats
import java.time.Instant
import java.time.ZoneId
import kotlin.time.Duration.Companion.seconds

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class ReadingStreakViewModel(
    localReads: LocalReads,
    preferences: FriendsPreferences,
) : ViewModel() {

    /** Null when the card is turned off. */
    val stats: StateFlow<ReadingStreakStats?> = combine(
        localReads.subscribeReadTimes(),
        preferences.showStreakCard.changes(),
    ) { reads, show ->
        if (show) ReadingStreakStats.compute(reads, Instant.now(), ZoneId.systemDefault()) else null
    }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds), null)
}
