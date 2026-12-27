package mihon.feature.novels.ui

import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.novels.NovelFiles
import mihon.feature.novels.NovelImporter
import mihon.feature.novels.NovelLibraryFilter
import mihon.feature.novels.NovelLibraryLogic
import mihon.feature.novels.NovelPreferences
import mihon.feature.novels.NovelSync
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.NovelCategory
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelRepository

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class NovelLibraryViewModel(
    private val novels: NovelRepository,
    private val categoryRepository: NovelCategoryRepository,
    private val preferences: NovelPreferences,
    private val importer: NovelImporter,
    private val sync: NovelSync,
    private val files: NovelFiles,
) : ViewModel() {

    data class State(
        val loading: Boolean = true,
        /** The library after the filters and the sort. */
        val items: List<LibraryNovel> = emptyList(),
        val total: Int = 0,
        val categories: List<NovelCategory> = emptyList(),
        val categoryId: Long? = null,
        val filters: Set<NovelLibraryFilter> = emptySet(),
        val importing: Boolean = false,
        val refreshing: Boolean = false,
    )

    sealed interface Event {
        data class Imported(val novelId: Long, val title: String, val isNew: Boolean) : Event
        data class Failed(val message: String) : Event
        data class Updated(val chapters: Int) : Event
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    private val _events = MutableSharedFlow<Event>(extraBufferCapacity = 4)
    val events: SharedFlow<Event> = _events.asSharedFlow()

    private val categoryId = MutableStateFlow<Long?>(null)

    init {
        viewModelScope.launch {
            combine(
                novels.getLibraryAsFlow(),
                categoryRepository.getAllAsFlow(),
                categoryId,
                preferences.libraryFilters.changes(),
                combine(
                    preferences.librarySort.changes(),
                    preferences.librarySortDescending.changes(),
                ) { sort, descending -> sort to descending },
            ) { library, categories, category, filterNames, order ->
                val filters = filterNames.mapNotNull { name ->
                    NovelLibraryFilter.entries.firstOrNull { it.name == name }
                }
                    .toSet()
                val shown = NovelLibraryLogic.filter(library, filters, category) {
                    NovelIds.isBookEntry(it.novel) || files.hasDownloads(it.id)
                }
                State(
                    loading = false,
                    items = NovelLibraryLogic.sort(shown, order.first, order.second),
                    total = library.size,
                    categories = categories,
                    categoryId = category?.takeIf { id -> categories.any { it.id == id } },
                    filters = filters,
                )
            }.collect { next -> _state.update { next.copy(importing = it.importing, refreshing = it.refreshing) } }
        }
    }

    fun selectCategory(id: Long?) {
        categoryId.value = id
    }

    fun toggleFilter(filter: NovelLibraryFilter) {
        val current = preferences.libraryFilters.get()
        preferences.libraryFilters.set(if (filter.name in current) current - filter.name else current + filter.name)
    }

    fun import(uri: Uri) {
        viewModelScope.launch {
            _state.update { it.copy(importing = true) }
            try {
                val result = importer.import(uri)
                _events.tryEmit(Event.Imported(result.novelId, result.title, result.isNew))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _events.tryEmit(Event.Failed(e.message.orEmpty()))
            } finally {
                _state.update { it.copy(importing = false) }
            }
        }
    }

    /** Checks every plugin novel of the library for new chapters; one that fails is skipped. */
    fun refresh() {
        if (_state.value.refreshing) return
        viewModelScope.launch {
            _state.update { it.copy(refreshing = true) }
            val added = sync.refreshLibrary()
            _state.update { it.copy(refreshing = false) }
            _events.tryEmit(Event.Updated(added))
        }
    }

    /** Checks the novels of the shown category (all of them when none is picked) for new chapters. */
    fun refreshCategory() {
        val category = _state.value.categoryId ?: return refresh()
        if (_state.value.refreshing) return
        viewModelScope.launch {
            _state.update { it.copy(refreshing = true) }
            val added = sync.refreshAll(
                novels.getLibrary().filter { category in it.categoryIds }.map { it.novel },
            )
            _state.update { it.copy(refreshing = false) }
            _events.tryEmit(Event.Updated(added))
        }
    }

    /** A random novel of the shown library (its category and filters), or null when it is empty. */
    fun randomEntry(): Long? = _state.value.items.randomOrNull()?.id

    /** Pins [item] to the top of the library, or unpins it. */
    fun togglePin(item: LibraryNovel) {
        viewModelScope.launch {
            novels.setPinned(listOf(item.id), if (item.pinnedAt > 0) 0 else System.currentTimeMillis())
        }
    }

    fun remove(novelId: Long) {
        viewModelScope.launch { novels.setFavorite(novelId, false) }
    }
}
