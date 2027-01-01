package mihon.feature.friends.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.feature.friends.data.ActivityDays
import mihon.feature.friends.data.FeedRow
import mihon.feature.friends.data.FriendsRepository
import mihon.feature.friends.domain.LeaguePeriods
import tachiyomi.core.common.util.system.logcat
import java.time.ZoneId

/** v5 profile data: published library stats and each player's activity, paged. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class)
class ProfileExtrasViewModel(val repository: FriendsRepository) : ViewModel() {

    data class Feed(
        val rows: List<FeedRow> = emptyList(),
        val loading: Boolean = false,
        /** The server has nothing older. */
        val exhausted: Boolean = false,
        val failed: Boolean = false,
    )

    val feeds: StateFlow<Map<String, Feed>>
        field = MutableStateFlow(emptyMap())

    /** The Arena time zone: from the loaded snapshot, else the league row. */
    val zone: ZoneId
        get() = repository.snapshot.value?.zone ?: LeaguePeriods.zone(repository.account.value.arena?.timezone)

    fun loadStats(userId: String) {
        viewModelScope.launch {
            try {
                repository.loadProfileStats(userId)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Loading library stats failed" }
            }
        }
    }

    /** Loads the newest page ([reset]) or the next older one. */
    fun loadFeed(userId: String, reset: Boolean) {
        val current = feeds.value[userId] ?: Feed()
        if (current.loading || (!reset && current.exhausted)) return
        val before = if (reset) null else current.rows.lastOrNull()?.readInstant
        update(userId) { it.copy(loading = true) }
        viewModelScope.launch {
            try {
                val page = repository.playerFeed(userId, before)
                update(userId) {
                    Feed(
                        rows = ActivityDays.merge(if (reset) emptyList() else it.rows, page),
                        exhausted = page.size < ActivityDays.PAGE_SIZE,
                    )
                }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Loading activity failed" }
                update(userId) { it.copy(loading = false, failed = true) }
            }
        }
    }

    private fun update(userId: String, change: (Feed) -> Feed) =
        feeds.update { it + (userId to change(it[userId] ?: Feed())) }
}
