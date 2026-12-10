package mihon.feature.novels.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mihon.feature.novels.NovelPluginSettings
import mihon.feature.novels.runtime.InstalledNovelPlugin
import mihon.feature.novels.runtime.NovelPluginStore
import mihon.feature.novels.runtime.NovelRepoEntry
import mihon.feature.novels.runtime.NovelRuntimeException
import mihon.feature.novels.runtime.NovelSourceManager
import shiori.domain.novel.model.NovelSourceRepo
import shiori.domain.novel.repository.NovelSourceRepoRepository

/** Repositories, installed plugins and the catalog, for Browse and Manage sources. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class NovelSourcesViewModel(
    private val manager: NovelSourceManager,
    private val repoRepository: NovelSourceRepoRepository,
) : ViewModel() {

    data class State(
        val loaded: Boolean = false,
        val installed: List<InstalledNovelPlugin> = emptyList(),
        /** Plugins whose file is missing or changed: shown as broken, not run. */
        val broken: List<InstalledNovelPlugin> = emptyList(),
        val repos: List<NovelSourceRepo> = emptyList(),
        val catalog: List<NovelRepoEntry> = emptyList(),
        val catalogLoading: Boolean = false,
        /** Repositories that could not be fetched, by url. */
        val failures: Map<String, String> = emptyMap(),
        /** The browser check each failing repository shows, by repository url: the address to open. */
        val checks: Map<String, String> = emptyMap(),
        /** Newer catalog entries, by plugin id. */
        val updates: Map<String, NovelRepoEntry> = emptyMap(),
        val busy: Set<String> = emptySet(),
        val query: String = "",
        /** Installed plugins that declare `pluginSettings`, by source id (found by loading each one once). */
        val withSettings: Set<Long> = emptySet(),
        /** Installed plugins that offer whole-book files (`describe().bookFiles`), by source id. */
        val bookFiles: Set<Long> = emptySet(),
    )

    sealed interface Event {
        data class Message(val text: String) : Event

        /** A browser check stopped something: "Pass the check" opens [url]; [pluginId] is the install to redo after. */
        data class Check(val text: String, val url: String, val pluginId: String? = null) : Event
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    private val _events = MutableSharedFlow<Event>(extraBufferCapacity = 4)
    val events: SharedFlow<Event> = _events.asSharedFlow()

    init {
        reload()
    }

    /** Re-reads what is on disk and in the database; the catalog is fetched by [loadCatalog]. */
    fun reload() {
        viewModelScope.launch {
            val scan = withContext(Dispatchers.IO) { manager.installed() }
            val repos = repoRepository.getAll()
            _state.update { it.copy(loaded = true, installed = scan.valid, broken = scan.corrupt, repos = repos) }
            val known = _state.value.withSettings + _state.value.bookFiles
            val ids = scan.valid.map { p -> p.sourceId }.toSet()
            val loaded = scan.valid.filter { it.sourceId !in known }.mapNotNull { plugin ->
                runCatching { manager.plugin(plugin.sourceId) }.getOrNull()?.let { plugin.sourceId to it.description }
            }
            _state.update { state ->
                state.copy(
                    withSettings = (
                        state.withSettings + loaded.filter { (_, d) ->
                            NovelPluginSettings.definitions(d.pluginSettings).isNotEmpty()
                        }.map { it.first }
                        ).intersect(ids),
                    bookFiles = (
                        state.bookFiles + loaded.filter {
                            it.second.bookFiles
                        }.map { it.first }
                        ).intersect(ids),
                )
            }
        }
    }

    fun loadCatalog() {
        if (_state.value.catalogLoading) return
        viewModelScope.launch {
            _state.update { it.copy(catalogLoading = true) }
            try {
                val (indexes, errors) = manager.allIndexResults()
                val failures = errors.mapValues { it.value.message ?: it.value.toString() }
                val checks = errors.mapNotNull { (repo, error) ->
                    (error as? NovelRuntimeException.Challenge)?.let { repo to (it.url ?: repo) }
                }.toMap()
                val catalog = indexes.flatMap { it.entries }.distinctBy { it.pluginId }
                val installed = _state.value.installed
                val updates = NovelPluginStore.updates(installed, indexes).associate { (plugin, entry) ->
                    plugin.pluginId to entry
                }
                _state.update { it.copy(catalog = catalog, failures = failures, checks = checks, updates = updates) }
            } finally {
                _state.update { it.copy(catalogLoading = false) }
            }
        }
    }

    fun search(query: String) = _state.update { it.copy(query = query) }

    fun addRepository(url: String, then: () -> Unit = {}) {
        viewModelScope.launch {
            try {
                manager.addRepository(url)
                reload()
                loadCatalog()
                then()
            } catch (e: CancellationException) {
                throw e
            } catch (e: NovelRuntimeException.Challenge) {
                // The repository was saved: its row offers the check, and the list fills in once it is passed.
                reload()
                loadCatalog()
                _events.tryEmit(Event.Check(e.message.orEmpty(), e.url ?: url.trim()))
                then()
            } catch (e: Exception) {
                _events.tryEmit(Event.Message(e.message.orEmpty()))
            }
        }
    }

    fun removeRepository(url: String) {
        viewModelScope.launch {
            manager.removeRepository(url)
            reload()
            loadCatalog()
        }
    }

    fun install(entry: NovelRepoEntry) = run(entry.pluginId, entry) {
        manager.install(entry)
    }

    fun uninstall(plugin: InstalledNovelPlugin) = run(plugin.pluginId) {
        manager.uninstall(plugin)
    }

    fun updateAll() {
        _state.value.updates.values.forEach(::install)
    }

    private fun run(pluginId: String, entry: NovelRepoEntry? = null, block: suspend () -> Unit) {
        viewModelScope.launch {
            _state.update { it.copy(busy = it.busy + pluginId) }
            try {
                block()
                reload()
                if (_state.value.catalog.isNotEmpty()) loadCatalog()
            } catch (e: CancellationException) {
                throw e
            } catch (e: NovelRuntimeException.Challenge) {
                val address = e.url ?: entry?.scriptUrl
                _events.tryEmit(
                    if (address == null) {
                        Event.Message(e.message.orEmpty())
                    } else {
                        Event.Check(e.message.orEmpty(), address, entry?.pluginId)
                    },
                )
            } catch (e: Exception) {
                _events.tryEmit(Event.Message(e.message.orEmpty()))
            } finally {
                _state.update { it.copy(busy = it.busy - pluginId) }
            }
        }
    }
}
