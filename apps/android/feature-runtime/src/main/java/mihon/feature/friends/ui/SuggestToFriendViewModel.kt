package mihon.feature.friends.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.tachiyomi.source.Source
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.feature.friends.data.BoardRow
import mihon.feature.friends.data.FriendsAccount
import mihon.feature.friends.data.FriendsRepository
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.manga.model.Manga

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class SuggestToFriendViewModel(private val repository: FriendsRepository) : ViewModel() {

    /** Signed in to the Arena. */
    val canSuggest: StateFlow<Boolean> = repository.account
        .map(::signedIn)
        .stateIn(viewModelScope, SharingStarted.Eagerly, signedIn(repository.account.value))

    /** The Arena's other players, null while loading. */
    val players: StateFlow<List<BoardRow>?>
        field = MutableStateFlow(null)

    private val _sending = MutableStateFlow(false)
    val sending = _sending.asStateFlow()

    fun loadPlayers(onError: (String) -> Unit) {
        viewModelScope.launch {
            try {
                val me = repository.account.value.userId
                players.value = repository.arenaPlayers()
                    .filter { it.userId != me }
                    .sortedBy { it.displayName.lowercase() }
            } catch (e: Exception) {
                logcat(LogPriority.ERROR, e)
                players.value = emptyList()
                onError(e.message ?: e.javaClass.simpleName)
            }
        }
    }

    fun send(
        friends: List<BoardRow>,
        manga: Manga,
        source: Source,
        note: String,
        onResult: (Result<List<BoardRow>>) -> Unit,
    ) {
        if (_sending.value) return
        _sending.value = true
        viewModelScope.launch {
            val result = runCatching {
                repository.suggest(
                    friends = friends.map { it.userId },
                    sourceId = source.id,
                    sourceName = source.name,
                    mangaUrl = manga.url,
                    title = manga.title,
                    coverUrl = manga.thumbnailUrl,
                    genres = manga.genre,
                    note = note,
                )
                friends
            }
            result.exceptionOrNull()?.let { logcat(LogPriority.ERROR, it) }
            _sending.value = false
            onResult(result)
        }
    }

    private fun signedIn(account: FriendsAccount) = account.configured && account.userId != null
}
