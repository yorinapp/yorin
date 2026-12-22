package mihon.feature.friends.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.feature.friends.data.ArenaSocial
import mihon.feature.friends.data.BoardRow
import mihon.feature.friends.data.FriendsRepository
import mihon.feature.friends.domain.FeedComment
import mihon.feature.friends.domain.LeaguePeriod
import mihon.feature.friends.domain.Reactions
import mihon.feature.friends.domain.ReadKey
import mihon.feature.friends.domain.ReadSocial
import tachiyomi.core.common.util.system.logcat

/** Reactions and comments under feed reads (README v6, section 3). */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class FeedSocialViewModel(
    private val social: ArenaSocial,
    private val repository: FriendsRepository,
) : ViewModel() {

    val reads: StateFlow<Map<ReadKey, ReadSocial>> = social.social

    val players: StateFlow<Map<String, BoardRow>> = repository.snapshot
        .map { snapshot -> snapshot?.boards?.get(LeaguePeriod.ALL).orEmpty().associateBy { it.userId } }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyMap())

    val myId: String? get() = repository.myId

    fun load(keys: List<ReadKey>) {
        if (keys.isEmpty()) return
        viewModelScope.launch {
            try {
                social.load(keys)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Loading reactions and comments failed" }
            }
        }
    }

    fun react(read: ReadKey, emoji: String, onError: (String) -> Unit) {
        val me = myId ?: return
        val current = reads.value[read]?.reactions?.firstOrNull { it.reactorId == me }?.emoji
        launch(onError) { social.react(read, Reactions.toggle(current, emoji)) }
    }

    fun comment(read: ReadKey, text: String, onError: (String) -> Unit, onSent: () -> Unit) =
        launch(onError) {
            social.comment(read, text)
            onSent()
        }

    fun delete(comment: FeedComment, onError: (String) -> Unit) = launch(onError) { social.deleteComment(comment) }

    private fun launch(onError: (String) -> Unit, block: suspend () -> Unit) {
        viewModelScope.launch {
            try {
                block()
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e)
                onError(e.message ?: e.javaClass.simpleName)
            }
        }
    }
}
