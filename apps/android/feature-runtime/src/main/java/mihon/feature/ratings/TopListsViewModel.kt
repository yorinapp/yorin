package mihon.feature.ratings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import mihon.feature.common.utils.seriesKey
import mihon.feature.queue.BingeQueue
import tachiyomi.domain.manga.model.Manga

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class TopListsViewModel(
    private val ratings: PersonalRatings,
    private val queue: BingeQueue,
) : ViewModel() {

    val lists: StateFlow<List<TopList>> = ratings.topLists.changes()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ratings.topLists.get())

    /** The series of list [id], in its order. */
    fun entries(id: Long) = ratings.topLists.changes()
        .map { lists -> queue.resolve(lists.find { it.id == id }?.entries.orEmpty(), emptyList()) }

    fun create(name: String) = ratings.createList(name)

    fun rename(id: Long, name: String) = ratings.renameList(id, name)

    fun delete(id: Long) = ratings.deleteList(id)

    fun move(id: Long, from: Int, to: Int) = ratings.move(id, from, to)

    fun remove(id: Long, manga: Manga) = ratings.remove(id, manga.seriesKey)
}
