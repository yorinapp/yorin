package eu.kanade.tachiyomi.ui.manga.track

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import eu.kanade.domain.track.model.toDbTrack
import eu.kanade.tachiyomi.data.track.TrackerManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.core.metro.AppCoroutineScope
import tachiyomi.domain.track.model.Track

@AssistedInject
class TrackChapterSelectorViewModel(
    @Assisted private val track: Track,
    @Assisted private val trackerId: Long,
    @AppCoroutineScope private val appScope: CoroutineScope,
    trackerManager: TrackerManager,
) : ViewModel() {

    val state: StateFlow<State>
        field = MutableStateFlow<State>(State(track.lastChapterRead.toInt()))

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(track: Track, trackerId: Long): TrackChapterSelectorViewModel
    }

    val tracker = trackerManager.get(trackerId)!!

    fun getRange(): Iterable<Int> {
        val endRange = if (track.totalChapters > 0) {
            track.totalChapters
        } else {
            10000
        }
        return 0..endRange.toInt()
    }

    fun setSelection(selection: Int) {
        state.update { it.copy(selection = selection) }
    }

    fun setChapter() {
        appScope.launch {
            tracker.setRemoteLastChapterRead(track.toDbTrack(), state.value.selection)
        }
    }

    @Immutable
    data class State(
        val selection: Int,
    )
}
