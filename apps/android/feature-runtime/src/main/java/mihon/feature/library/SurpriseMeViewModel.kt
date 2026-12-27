package mihon.feature.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.tachiyomi.data.track.TrackerManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import tachiyomi.domain.chapter.interactor.GetChaptersByMangaId
import tachiyomi.domain.manga.interactor.GetLibraryManga
import tachiyomi.domain.track.interactor.GetTracksPerManga
import kotlin.time.Clock

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class SurpriseMeViewModel(
    private val getLibraryManga: GetLibraryManga,
    private val getTracksPerManga: GetTracksPerManga,
    private val getChaptersByMangaId: GetChaptersByMangaId,
    private val trackerManager: TrackerManager,
    private val preferences: LibraryExtrasPreferences,
) : ViewModel() {

    sealed interface State {
        data object Loading : State
        data object Empty : State
        data class Picked(val candidate: SurpriseLogic.Candidate, val hasMore: Boolean) : State
    }

    private val _state = MutableStateFlow<State>(State.Loading)
    val state: StateFlow<State> = _state.asStateFlow()

    private var candidates = emptyList<SurpriseLogic.Candidate>()
    private val seen = mutableSetOf<Long>()

    init {
        viewModelScope.launch(Dispatchers.Default) {
            val library = getLibraryManga.subscribe().first().distinctBy { it.id }
            val badges = getTracksPerManga.await()
                .mapNotNull { (id, tracks) -> TrackBadge.summary(tracks, trackerManager)?.let { id to it } }
                .toMap()
            candidates = SurpriseLogic.candidates(library, badges, preferences.stalledDays.get(), Clock.System.now())
            another()
        }
    }

    fun another() {
        if (seen.size >= candidates.size) seen.clear()
        val next = SurpriseLogic.pick(candidates, seen)
        if (next == null) {
            _state.value = State.Empty
            return
        }
        seen += next.item.id
        _state.value = State.Picked(next, candidates.size > 1)
    }

    suspend fun nextChapterId(mangaId: Long): Long? = withContext(Dispatchers.IO) {
        LibraryInsights.nextChapter(getChaptersByMangaId.await(mangaId, applyScanlatorFilter = true))?.id
    }
}
