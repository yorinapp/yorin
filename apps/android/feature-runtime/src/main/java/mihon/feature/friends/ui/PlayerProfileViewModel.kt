package mihon.feature.friends.ui

import androidx.lifecycle.ViewModel
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import mihon.feature.friends.data.FriendsRepository

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class PlayerProfileViewModel(val repository: FriendsRepository) : ViewModel()
