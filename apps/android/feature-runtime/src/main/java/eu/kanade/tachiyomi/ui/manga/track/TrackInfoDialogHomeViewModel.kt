package eu.kanade.tachiyomi.ui.manga.track

import android.content.Context
import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import eu.kanade.domain.track.interactor.RefreshTracks
import eu.kanade.domain.track.model.toDbTrack
import eu.kanade.tachiyomi.data.track.EnhancedTracker
import eu.kanade.tachiyomi.data.track.TrackerManager
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.manga.interactor.GetManga
import tachiyomi.domain.source.service.SourceManager
import tachiyomi.domain.track.interactor.GetTracks
import tachiyomi.domain.track.model.Track
import tachiyomi.i18n.MR

@AssistedInject
class TrackInfoDialogHomeViewModel(
    @Assisted private val mangaId: Long,
    @Assisted private val sourceId: Long,
    @AppCoroutineScope private val appScope: CoroutineScope,
    private val context: Context,
    private val getTracks: GetTracks,
    private val getManga: GetManga,
    private val trackerManager: TrackerManager,
    private val sourceManager: SourceManager,
    private val refreshTracks: RefreshTracks,
) : ViewModel() {

    val state: StateFlow<State>
        field = MutableStateFlow<State>(State())

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(mangaId: Long, sourceId: Long): TrackInfoDialogHomeViewModel
    }

    init {
        viewModelScope.launch {
            refreshTrackers()
        }

        viewModelScope.launch {
            getTracks.subscribe(mangaId)
                .catch { logcat(LogPriority.ERROR, it) }
                .distinctUntilChanged()
                .map { it.mapToTrackItem() }
                .collectLatest { trackItems -> state.update { it.copy(trackItems = trackItems) } }
        }
    }

    fun registerEnhancedTracking(item: TrackItem) {
        item.tracker as EnhancedTracker
        appScope.launch {
            val manga = getManga.await(mangaId) ?: return@launch
            try {
                val matchResult = item.tracker.match(manga) ?: throw Exception()
                item.tracker.register(matchResult, mangaId)
            } catch (_: Exception) {
                withContext(Dispatchers.Main) {
                    context.toast(MR.strings.error_no_match)
                }
            }
        }
    }

    private suspend fun refreshTrackers() {
        refreshTracks.await(mangaId)
            .filter { it.first != null }
            .forEach { (track, e) ->
                logcat(LogPriority.ERROR, e) {
                    "Failed to refresh track data mangaId=$mangaId for service ${track!!.id}"
                }
                withContext(Dispatchers.Main) {
                    context.toast(
                        context.stringResource(
                            MR.strings.track_error,
                            track!!.name,
                            e.message ?: "",
                        ),
                    )
                }
            }
    }

    fun togglePrivate(item: TrackItem) {
        appScope.launch {
            item.tracker.setRemotePrivate(item.track!!.toDbTrack(), !item.track.private)
        }
    }

    private suspend fun List<Track>.mapToTrackItem(): List<TrackItem> {
        val loggedInTrackers = trackerManager.loggedInTrackers()
        val source = sourceManager.getOrStub(sourceId)
        return loggedInTrackers
            // Map to TrackItem
            .map { service -> TrackItem(find { it.trackerId == service.id }, service) }
            // Show only if the service supports this manga's source
            .filter { (it.tracker as? EnhancedTracker)?.accept(source) ?: true }
    }

    @Immutable
    data class State(
        val trackItems: List<TrackItem> = emptyList(),
    )
}
