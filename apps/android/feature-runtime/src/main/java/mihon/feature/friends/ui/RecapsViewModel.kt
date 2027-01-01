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
import mihon.feature.friends.data.FriendsRepository

/** The Arena model for the recap screens, built from the loaded snapshot. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class RecapsViewModel(repository: FriendsRepository) : ViewModel() {

    val arena: StateFlow<ArenaUiModel?> = combine(repository.account, repository.snapshot) { account, snapshot ->
        val myId = account.userId
        if (snapshot != null && myId != null) ArenaUiModel.build(snapshot, myId) else null
    }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)
}
