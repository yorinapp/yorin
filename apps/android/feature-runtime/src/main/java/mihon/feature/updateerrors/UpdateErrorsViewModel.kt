package mihon.feature.updateerrors

import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class UpdateErrorsViewModel(
    private val context: Context,
    store: UpdateErrorStore,
) : ViewModel() {

    data class State(
        val errors: List<UpdateError> = emptyList(),
        val lastUpdate: Long = 0,
        /** Titles whose retry was asked for and has not ended. */
        val retrying: Set<Pair<UpdateErrorKind, Long>> = emptySet(),
    )

    /** The retries asked for, with the time of each. */
    private val requested = MutableStateFlow<Map<Pair<UpdateErrorKind, Long>, Long>>(emptyMap())

    val state: StateFlow<State> = combine(store.log, requested) { log, asked ->
        State(
            errors = log.errors,
            lastUpdate = log.lastUpdate,
            retrying = asked.filter { (key, at) -> (log.finishedAt[key.first] ?: 0) < at }.keys,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), State())

    fun retry(errors: List<UpdateError>) {
        if (errors.isEmpty()) return
        val now = System.currentTimeMillis()
        requested.update { it + errors.associate { error -> (error.kind to error.id) to now } }
        UpdateErrorRetry.retry(context, errors)
    }
}
