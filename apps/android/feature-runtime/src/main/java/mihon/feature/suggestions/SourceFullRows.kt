package mihon.feature.suggestions

import androidx.compose.runtime.Immutable
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import logcat.LogPriority
import tachiyomi.core.common.util.system.logcat

/** The full From <source> list as shown; [round] counts the pages loaded, so a scrolled-down grid asks again. */
@Immutable
data class SourceFullState(
    val row: RowState<SourceCard> = RowState.Idle,
    val loadingMore: Boolean = false,
    val hasMore: Boolean = false,
    val round: Int = 0,
)

/** Loads a [SourceFullList] for a page's view model. [open] gives null when the series has no source to search. */
class SourceFullRows(private val scope: CoroutineScope, private val open: suspend () -> SourceFullList?) {
    private val mutableState = MutableStateFlow(SourceFullState())
    val state: StateFlow<SourceFullState> = mutableState
    private var list: SourceFullList? = null

    fun load(retry: Boolean) {
        val row = mutableState.value.row
        if (row != RowState.Idle && !(retry && row == RowState.Failed)) return
        mutableState.value = SourceFullState(RowState.Loading)
        scope.launch {
            mutableState.value = try {
                val opened = open()
                list = opened
                if (opened == null) SourceFullState(RowState.Empty) else next(opened, round = 1)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Suggestions from the source failed" }
                SourceFullState(RowState.Failed)
            }
        }
    }

    fun loadMore() {
        val current = list ?: return
        val state = mutableState.value
        if (state.loadingMore || !state.hasMore) return
        mutableState.update { it.copy(loadingMore = true) }
        scope.launch { mutableState.value = next(current, state.round + 1) }
    }

    private suspend fun next(list: SourceFullList, round: Int): SourceFullState {
        val cards = list.loadNext()
        val row = if (cards.isEmpty() && !list.hasMore) RowState.Empty else RowState.Loaded(cards)
        return SourceFullState(row, hasMore = list.hasMore, round = round)
    }
}
