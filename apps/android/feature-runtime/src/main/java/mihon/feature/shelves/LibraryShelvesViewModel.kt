package mihon.feature.shelves

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import mihon.feature.queue.BingeQueue
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.manga.interactor.GetLibraryManga
import tachiyomi.domain.manga.model.Manga
import kotlin.time.Clock

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class LibraryShelvesViewModel(
    getLibraryManga: GetLibraryManga,
    preferences: SmartShelfPreferences,
    private val queue: BingeQueue,
) : ViewModel() {

    private val library = getLibraryManga.subscribe().map { list -> list.distinctBy { it.id } }

    val shelves: StateFlow<List<Pair<SmartShelf, List<LibraryManga>>>> =
        combine(library, preferences.enabled.changes()) { library, enabled ->
            SmartShelfLogic.build(library, enabled, Clock.System.now())
        }
            .flowOn(Dispatchers.Default)
            .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val queued: StateFlow<List<Manga>> = combine(queue.changes(), library) { keys, library ->
        queue.resolve(keys, library.map { it.manga })
    }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    fun addToQueue(manga: List<Manga>) = queue.add(manga)
}
