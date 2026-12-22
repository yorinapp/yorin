package mihon.feature.friends.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import mihon.feature.friends.data.FriendsAccount
import mihon.feature.friends.data.FriendsRepository
import mihon.feature.friends.domain.LeaguePeriod
import kotlin.time.Duration.Companion.seconds

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class FriendsProfileViewModel(
    private val repository: FriendsRepository,
) : ViewModel() {

    private val busy = MutableStateFlow(false)

    private val _events = Channel<Event>(Channel.UNLIMITED)
    val events = _events.receiveAsFlow()

    val state: StateFlow<State> = combine(repository.account, repository.snapshot, busy) { account, snapshot, busy ->
        val userId = account.userId
        val month = if (snapshot != null && userId != null) {
            LeagueUiModel.build(snapshot, userId, LeaguePeriod.MONTH)
        } else {
            null
        }
        State(
            account = account,
            earnedTitles = month?.titlesOf(userId!!)?.map { it.text }.orEmpty(),
            profile = if (snapshot != null &&
                userId != null
            ) {
                PlayerProfileModel.build(snapshot, userId, userId)
            } else {
                null
            },
            busy = busy,
        )
    }
        .flowOn(Dispatchers.Default)
        .stateIn(
            viewModelScope,
            SharingStarted.WhileSubscribed(5.seconds.inWholeMilliseconds),
            State(repository.account.value),
        )

    fun save(name: String, avatar: ByteArray?, title: String?) = run(Event.Saved) {
        repository.updateProfile(name, avatar, title)
    }

    fun reset() = run(Event.Reset) { repository.resetPlayer() }

    private fun run(done: Event, block: suspend () -> Unit) {
        busy.value = true
        viewModelScope.launch {
            try {
                block()
                _events.send(done)
            } catch (e: Exception) {
                _events.send(Event.Error(e.message ?: e.javaClass.simpleName))
            } finally {
                busy.value = false
            }
        }
    }

    data class State(
        val account: FriendsAccount,
        val earnedTitles: List<String> = emptyList(),
        val profile: PlayerProfileModel? = null,
        val busy: Boolean = false,
    )

    sealed interface Event {
        data class Error(val message: String) : Event
        data object Saved : Event
        data object Reset : Event
    }
}
