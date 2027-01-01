package eu.kanade.presentation.more.settings.screen.debug

import android.content.Context
import android.text.format.DateFormat
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.work.WorkInfo
import androidx.work.WorkQuery
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.tachiyomi.util.lang.toDateTimestampString
import eu.kanade.tachiyomi.util.system.workManager
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.datetime.TimeZone
import kotlinx.datetime.toLocalDateTime
import mihon.app.di.appGraph
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.time.Instant

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class WorkerInfoViewModel(
    context: Context,
) : ViewModel() {

    private val workManager = context.workManager
    private val dateFormatPref = context.appGraph.uiPreferences.dateFormat
    private val timeFormatPref = context.appGraph.uiPreferences.timeFormat
    private val is24HourSystem = MutableStateFlow(DateFormat.is24HourFormat(context))

    private val dateTimeFormatter = combine(
        dateFormatPref.changes(),
        timeFormatPref.changes(),
        is24HourSystem,
    ) { date, time, is24 ->
        UiPreferences.dateTimeFormat(date, time, Locale.getDefault(), is24)
    }

    fun onSystemTimeFormatChanged(value: Boolean) {
        is24HourSystem.value = value
    }

    val finished = combine(
        workManager.getWorkInfosFlow(
            WorkQuery.fromStates(WorkInfo.State.SUCCEEDED, WorkInfo.State.FAILED, WorkInfo.State.CANCELLED),
        ),
        dateTimeFormatter,
        ::constructString,
    )
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(), "")

    val running = combine(
        workManager.getWorkInfosFlow(WorkQuery.fromStates(WorkInfo.State.RUNNING)),
        dateTimeFormatter,
        ::constructString,
    )
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(), "")

    val enqueued = combine(
        workManager.getWorkInfosFlow(WorkQuery.fromStates(WorkInfo.State.ENQUEUED)),
        dateTimeFormatter,
        ::constructString,
    )
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(), "")

    private fun constructString(
        list: List<WorkInfo>,
        dateTimeFormatter: DateTimeFormatter,
    ) = buildString {
        if (list.isEmpty()) {
            appendLine("-")
        } else {
            list.forEach { workInfo ->
                appendLine("Id: ${workInfo.id}")
                appendLine("Tags:")
                workInfo.tags.forEach {
                    appendLine(" - $it")
                }
                appendLine("State: ${workInfo.state}")
                if (workInfo.state == WorkInfo.State.ENQUEUED) {
                    val timestamp = Instant.fromEpochMilliseconds(workInfo.nextScheduleTimeMillis)
                        .toLocalDateTime(TimeZone.currentSystemDefault())
                        .toDateTimestampString(dateTimeFormatter)
                    appendLine("Next scheduled run: $timestamp")
                    appendLine("Attempt #${workInfo.runAttemptCount + 1}")
                }
                appendLine()
            }
        }
    }
}
