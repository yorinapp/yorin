package eu.kanade.tachiyomi.ui.manga.track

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
import eu.kanade.tachiyomi.util.lang.convertEpochMillisZone
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.datetime.TimeZone
import mihon.core.metro.AppCoroutineScope
import tachiyomi.domain.track.model.Track
import kotlin.time.Clock

@AssistedInject
class TrackDateSelectorViewModel(
    @Assisted private val track: Track,
    @Assisted private val trackerId: Long,
    @Assisted private val start: Boolean,
    @AppCoroutineScope private val appScope: CoroutineScope,
    trackerManager: TrackerManager,
) : ViewModel() {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(track: Track, trackerId: Long, start: Boolean): TrackDateSelectorViewModel
    }

    private val tracker = trackerManager.get(trackerId)!!

    // In UTC
    val initialSelection: Long
        get() {
            val date = (if (start) track.startDate else track.finishDate) ?: Clock.System.now()
            return date.toEpochMilliseconds().convertEpochMillisZone(TimeZone.currentSystemDefault(), TimeZone.UTC)
        }

    // In UTC
    fun setDate(millis: Long) {
        // Convert to local time
        val localMillis = millis.convertEpochMillisZone(TimeZone.UTC, TimeZone.currentSystemDefault())
        appScope.launch {
            if (start) {
                tracker.setRemoteStartDate(track.toDbTrack(), localMillis)
            } else {
                tracker.setRemoteFinishDate(track.toDbTrack(), localMillis)
            }
        }
    }
}
