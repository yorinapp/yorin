package mihon.feature.friends.ui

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
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn
import mihon.feature.friends.data.FriendsPreferences
import mihon.feature.friends.data.FriendsRepository
import kotlin.time.Duration.Companion.seconds

@Immutable
data class ArenaSummary(
    val configured: Boolean,
    val registered: Boolean,
    val model: ArenaUiModel? = null,
    val showCard: Boolean = false,
    /** The 🃏 Shiori Cards button in the Library top bar (CARD_SPEC §16). */
    val showCardsButton: Boolean = false,
    /** The strip of my latest cards at the top of the Library. */
    val showCardsStrip: Boolean = false,
) {
    companion object {
        /** The Library cards strip: the setting on and a Friends account signed in (cards are per player). */
        fun showsCardsStrip(setting: Boolean, configured: Boolean, userId: String?): Boolean =
            setting && configured && userId != null
    }

    /** Own season place, or null before earning season XP. */
    val rank: Int? get() = model?.let { m -> m.me?.takeIf { it.seasonXp > 0 }?.let { m.seasonPlaces[it.userId] } }
}

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class ArenaSummaryViewModel(
    repository: FriendsRepository,
    preferences: FriendsPreferences,
) : ViewModel() {

    val summary: StateFlow<ArenaSummary> = combine(
        repository.account,
        repository.snapshot,
        preferences.showLibraryBanner.changes(),
        preferences.showCardsButton.changes(),
        preferences.showLibraryCards.changes(),
    ) { account, snapshot, showCard, showCards, showStrip ->
        val userId = account.userId
        ArenaSummary(
            configured = account.configured,
            registered = userId != null,
            model = if (snapshot != null && userId != null) ArenaUiModel.build(snapshot, userId) else null,
            showCard = showCard && account.configured,
            showCardsButton = showCards && account.configured && userId != null,
            showCardsStrip = ArenaSummary.showsCardsStrip(showStrip, account.configured, userId),
        )
    }
        .onEach { summary -> summary.model?.let { repository.recordQuests(ArenaUiModel.completedQuestKeys(it)) } }
        .flowOn(Dispatchers.Default)
        .stateIn(
            viewModelScope,
            SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds),
            ArenaSummary(configured = false, registered = false),
        )
}
