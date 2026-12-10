package mihon.feature.novels.ui

import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import mihon.feature.novels.NovelEffectiveSite
import mihon.feature.novels.NovelFilterDefinition
import mihon.feature.novels.NovelFilters
import mihon.feature.novels.NovelPluginSettings
import mihon.feature.novels.NovelSync
import mihon.feature.novels.runtime.NovelItem
import mihon.feature.novels.runtime.NovelPlugin
import mihon.feature.novels.runtime.NovelSourceManager
import tachiyomi.domain.library.service.LibraryPreferences

enum class NovelListing { POPULAR, LATEST, SEARCH }

@AssistedInject
class NovelSourceViewModel(
    @Assisted private val sourceId: Long,
    private val manager: NovelSourceManager,
    private val sync: NovelSync,
    private val libraryPreferences: LibraryPreferences,
) : ViewModel() {

    /** The manga source grid's columns: the library's portrait or landscape setting, adaptive at 0. */
    fun columns(landscape: Boolean): GridCells {
        val count = (if (landscape) libraryPreferences.landscapeColumns else libraryPreferences.portraitColumns).get()
        return if (count == 0) GridCells.Adaptive(128.dp) else GridCells.Fixed(count)
    }

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(sourceId: Long): NovelSourceViewModel
    }

    data class State(
        val name: String = "",
        val site: String = "",
        val listing: NovelListing = NovelListing.POPULAR,
        val query: String = "",
        val items: List<NovelItem> = emptyList(),
        val loading: Boolean = true,
        val loadingMore: Boolean = false,
        val endReached: Boolean = false,
        val error: Throwable? = null,
        val definitions: List<NovelFilterDefinition> = emptyList(),
        val filterValues: Map<String, JsonElement> = emptyMap(),
        /** The plugin declares `pluginSettings`: the overflow menu offers Settings. */
        val hasSettings: Boolean = false,
    ) {
        val activeFilters: Int get() = NovelFilters.changed(filterValues, definitions).size
    }

    sealed interface Event {
        data class Open(val novelId: Long) : Event
        data class Failed(val message: String) : Event
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    private val _events = MutableSharedFlow<Event>(extraBufferCapacity = 2)
    val events: SharedFlow<Event> = _events.asSharedFlow()

    private var plugin: NovelPlugin? = null
    private var page = 1
    private var job: Job? = null

    init {
        reload()
    }

    fun setListing(listing: NovelListing) {
        if (listing == _state.value.listing) return
        _state.update { it.copy(listing = listing) }
        if (listing != NovelListing.SEARCH || _state.value.query.isNotBlank()) reload()
    }

    fun search(query: String) {
        _state.update { it.copy(listing = NovelListing.SEARCH, query = query) }
        if (query.isNotBlank()) reload() else _state.update { it.copy(items = emptyList(), loading = false) }
    }

    fun setFilters(values: Map<String, JsonElement>) {
        _state.update { it.copy(filterValues = values) }
        reload()
    }

    fun reload() {
        job?.cancel()
        page = 1
        _state.update { it.copy(items = emptyList(), loading = true, error = null, endReached = false) }
        job = viewModelScope.launch { fetch(first = true) }
    }

    fun loadMore() {
        val current = _state.value
        if (current.loading || current.loadingMore || current.endReached || current.error != null) return
        job = viewModelScope.launch { fetch(first = false) }
    }

    private suspend fun fetch(first: Boolean) {
        if (!first) _state.update { it.copy(loadingMore = true) }
        try {
            val loaded = plugin ?: manager.plugin(sourceId).also { loaded ->
                plugin = loaded
                _state.update { current ->
                    val hasSettings = NovelPluginSettings.definitions(loaded.description.pluginSettings).isNotEmpty()
                    if (current.definitions.isNotEmpty()) {
                        current.copy(hasSettings = hasSettings)
                    } else {
                        val definitions = NovelFilters.definitions(loaded.description.filters)
                        current.copy(
                            name = loaded.description.name,
                            site = loaded.description.site,
                            definitions = definitions,
                            filterValues = definitions.associate { it.key to it.defaultValue },
                            hasSettings = hasSettings,
                        )
                    }
                }
            }
            val current = _state.value
            val fetched = when (current.listing) {
                NovelListing.SEARCH -> loaded.searchNovels(current.query.trim(), page)
                NovelListing.LATEST ->
                    loaded.popularNovels(page, true, NovelFilters.changed(current.filterValues, current.definitions))
                NovelListing.POPULAR ->
                    loaded.popularNovels(page, false, NovelFilters.changed(current.filterValues, current.definitions))
            }
            val known = _state.value.items.mapTo(HashSet()) { it.path }
            val fresh = fetched.filter { known.add(it.path) }
            page++
            _state.update {
                it.copy(
                    items = it.items + fresh,
                    // A plugin whose base URL is a setting declares a placeholder site: Open in browser uses the real one.
                    site = NovelEffectiveSite.of(
                        loaded.description.site,
                        fresh.map { n ->
                            n.path
                        },
                        loaded.requestedHosts(),
                    ),
                    loading = false,
                    loadingMore = false,
                    endReached = fresh.isEmpty(),
                )
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            _state.update { it.copy(loading = false, loadingMore = false, error = e) }
        }
    }

    fun challengePassed(host: String, userAgent: String?) {
        viewModelScope.launch { runCatching { manager.plugin(sourceId).challengePassed(host, userAgent) } }
    }

    /** Stores the entry and opens its page. */
    fun open(item: NovelItem) {
        viewModelScope.launch {
            try {
                _events.tryEmit(Event.Open(sync.open(sourceId, item).id))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _events.tryEmit(Event.Failed(e.message.orEmpty()))
            }
        }
    }
}
