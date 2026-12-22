package mihon.feature.novels.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.media.ui.search.SearchSections
import mihon.feature.media.ui.search.SearchTimeout
import mihon.feature.novels.NovelSync
import mihon.feature.novels.books.BookCatalogClient
import mihon.feature.novels.runtime.InstalledNovelPlugin
import mihon.feature.novels.runtime.NovelItem
import mihon.feature.novels.runtime.NovelSourceManager
import shiori.domain.novel.model.Novel
import shiori.domain.novel.repository.NovelRepository

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class NovelSearchViewModel(
    private val manager: NovelSourceManager,
    private val novels: NovelRepository,
    private val sync: NovelSync,
    private val catalogs: BookCatalogClient,
) : ViewModel() {

    /** One plugin's answer: items or the failure. */
    data class SourceResult(
        val plugin: InstalledNovelPlugin,
        val items: List<NovelItem> = emptyList(),
        val error: Throwable? = null,
        val loading: Boolean = true,
        /** When the answer came in (counts up), for the row order. */
        val arrived: Long = 0,
    ) {
        val kind: SearchRowKind get() = NovelSearchOrder.kind(loading, items.size, error)
    }

    data class State(
        val query: String = "",
        val library: List<Novel> = emptyList(),
        val sources: List<SourceResult> = emptyList(),
        val noSources: Boolean = false,
        val books: BookSearchState = BookSearchState(),
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    private var job: Job? = null
    private val arrivals = java.util.concurrent.atomic.AtomicLong()

    fun search(query: String) {
        job?.cancel()
        val text = query.trim()
        if (text.isEmpty()) {
            _state.value = State()
            return
        }
        job = viewModelScope.launch {
            val plugins = manager.installed().valid
            val library = SearchSections.rankLibrary(text, novels.getLibrary().map { it.novel }) { it.title }
            _state.value = State(
                text,
                library,
                plugins.map { SourceResult(it) },
                noSources = plugins.isEmpty(),
                books = BookSearchState(loading = true),
            )
            launch {
                val books = try {
                    BookSearchState(results = SearchTimeout.run { catalogs.search(text) })
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    BookSearchState(error = e)
                }
                _state.update { it.copy(books = books) }
            }
            plugins.map { plugin ->
                async {
                    val result = try {
                        SourceResult(
                            plugin,
                            SearchTimeout.run { manager.plugin(plugin.sourceId).searchNovels(text, 1) },
                            loading = false,
                            arrived = arrivals.incrementAndGet(),
                        )
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        SourceResult(plugin, error = e, loading = false, arrived = arrivals.incrementAndGet())
                    }
                    _state.update { current ->
                        current.copy(
                            sources = current.sources.map {
                                if (it.plugin.pluginId ==
                                    plugin.pluginId
                                ) {
                                    result
                                } else {
                                    it
                                }
                            },
                        )
                    }
                }
            }.awaitAll()
        }
    }

    /** The user confirmed [host]'s check in the web view from a row's "Confirm in browser": that source searches again. */
    fun confirmed(plugin: InstalledNovelPlugin, host: String?, userAgent: String?) {
        val text = _state.value.query
        if (text.isEmpty()) return
        _state.update { current ->
            current.copy(
                sources = current.sources.map {
                    if (it.plugin.pluginId ==
                        plugin.pluginId
                    ) {
                        SourceResult(plugin)
                    } else {
                        it
                    }
                },
            )
        }
        viewModelScope.launch {
            val result = try {
                val loaded = manager.plugin(plugin.sourceId)
                if (host != null) loaded.challengePassed(host, userAgent)
                SourceResult(
                    plugin,
                    SearchTimeout.run { loaded.searchNovels(text, 1) },
                    loading = false,
                    arrived = arrivals.incrementAndGet(),
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                SourceResult(plugin, error = e, loading = false, arrived = arrivals.incrementAndGet())
            }
            _state.update { current ->
                current.copy(
                    sources = current.sources.map {
                        if (it.plugin.pluginId ==
                            plugin.pluginId
                        ) {
                            result
                        } else {
                            it
                        }
                    },
                )
            }
        }
    }

    suspend fun open(sourceId: Long, item: NovelItem): Long = sync.open(sourceId, item).id
}
