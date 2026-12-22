package mihon.feature.novels.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import dev.zacsweers.metrox.viewmodel.ViewModelKey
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
import mihon.feature.novels.opds.BookCard
import mihon.feature.novels.opds.Gutenberg
import mihon.feature.novels.opds.NovelBookSources
import mihon.feature.novels.opds.Opds
import mihon.feature.novels.opds.OpdsFeed
import mihon.feature.novels.opds.OpdsGroup
import mihon.feature.novels.opds.OpdsNavLink
import mihon.feature.novels.opds.OpdsPublication
import mihon.feature.novels.opds.OpdsServerRecord
import mihon.feature.novels.opds.OpdsServers
import shiori.domain.novel.model.NovelIds

/** The saved book servers, for Browse and the add-server sheet. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class OpdsServersViewModel(private val servers: OpdsServers, private val sources: NovelBookSources) : ViewModel() {
    val list: StateFlow<List<OpdsServerRecord>> = servers.servers

    fun remove(sourceId: Long) = servers.remove(sourceId)

    fun hasPassword(sourceId: Long) = servers.hasPassword(sourceId)

    /**
     * Saves the server, then asks its start page once. The result is null when it answered, else why not (the server
     * stays saved: it may only be off for now).
     */
    suspend fun save(
        editing: Long?,
        name: String,
        url: String,
        user: String,
        password: String,
        clearPassword: Boolean,
    ): Pair<OpdsServerRecord, Throwable?> {
        val record = servers.save(editing, name, url, user, password, clearPassword)
        val problem = try {
            sources.serverFeed(record, record.url)
            null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            e
        }
        return record to problem
    }
}

/** What the sheet of a catalog book knows: in the library already, being added, or failed. */
data class BookAddState(val novelId: Long? = null, val adding: Boolean = false, val error: Throwable? = null)

/** A page of a server's catalog: shelves, links and books, with paging and search. */
@AssistedInject
class OpdsCatalogViewModel(
    @Assisted private val serverId: Long,
    @Assisted private val startUrl: String,
    private val sources: NovelBookSources,
    private val servers: OpdsServers,
) : ViewModel() {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(serverId: Long, startUrl: String): OpdsCatalogViewModel
    }

    data class State(
        val loading: Boolean = true,
        val loadingMore: Boolean = false,
        val error: Throwable? = null,
        val title: String = "",
        val navigation: List<OpdsNavLink> = emptyList(),
        val groups: List<OpdsGroup> = emptyList(),
        val items: List<OpdsPublication> = emptyList(),
        val next: String? = null,
        val searchable: Boolean = false,
        val selected: OpdsPublication? = null,
        val add: BookAddState = BookAddState(),
    )

    sealed interface Event {
        data class OpenSearch(val url: String, val terms: String) : Event
        data class Failed(val error: Throwable) : Event
        data object NoSearch : Event
    }

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()
    private val _events = MutableSharedFlow<Event>(extraBufferCapacity = 2)
    val events: SharedFlow<Event> = _events.asSharedFlow()

    private var root: OpdsFeed? = null
    private var job: Job? = null

    val server: OpdsServerRecord? get() = servers.record(serverId)

    init {
        reload()
    }

    /** Whether a cover at [url] needs the server's login (so it cannot be left to the image loader). */
    fun needsLogin(url: String): Boolean = server?.let { servers.access(it).headerFor(url) != null } == true

    suspend fun image(url: String): ByteArray? =
        server?.let { runCatching { sources.serverImage(it, url) }.getOrNull() }

    fun reload() {
        val record = server
        job?.cancel()
        _state.update { State() }
        if (record == null) {
            _state.update { it.copy(loading = false, error = IllegalStateException("removed")) }
            return
        }
        job = viewModelScope.launch {
            try {
                val feed = sources.serverFeed(record, startUrl.ifBlank { record.url })
                root = feed
                _state.update {
                    it.copy(
                        loading = false,
                        title = feed.title,
                        navigation = feed.navigation,
                        groups = feed.groups,
                        items = feed.publications,
                        next = feed.next,
                        searchable = feed.search != null,
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(loading = false, error = e) }
            }
        }
    }

    fun loadMore() {
        val current = _state.value
        val record = server ?: return
        val next = current.next ?: return
        if (current.loading || current.loadingMore || current.error != null) return
        _state.update { it.copy(loadingMore = true) }
        job = viewModelScope.launch {
            try {
                val feed = sources.serverFeed(record, next)
                _state.update {
                    val known = it.items.mapTo(HashSet()) { p -> p.key }
                    it.copy(
                        loadingMore = false,
                        items = it.items + feed.publications.filter { p -> known.add(p.key) },
                        next = feed.next?.takeIf { url -> url != next },
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // A failed page stops the paging; the books already shown stay.
                _state.update { it.copy(loadingMore = false, next = null) }
                _events.tryEmit(Event.Failed(e))
            }
        }
    }

    fun search(terms: String) {
        val record = server ?: return
        val feed = root ?: return
        if (terms.isBlank()) return
        viewModelScope.launch {
            try {
                val url = sources.serverSearch(record, feed, terms.trim())
                _events.tryEmit(if (url == null) Event.NoSearch else Event.OpenSearch(url, terms.trim()))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _events.tryEmit(Event.Failed(e))
            }
        }
    }

    fun select(publication: OpdsPublication?) {
        _state.update { it.copy(selected = publication, add = BookAddState()) }
        val record = server ?: return
        if (publication == null) return
        viewModelScope.launch {
            val novel = sources.inLibrary(record.sourceId, publication.key)
            _state.update { if (it.selected == publication) it.copy(add = it.add.copy(novelId = novel?.id)) else it }
        }
    }

    fun add() {
        val record = server ?: return
        val publication = _state.value.selected ?: return
        if (_state.value.add.adding) return
        _state.update { it.copy(add = BookAddState(adding = true)) }
        viewModelScope.launch {
            try {
                val imported = sources.addFromServer(record, publication)
                _state.update { it.copy(add = BookAddState(novelId = imported.novelId)) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(add = BookAddState(error = e)) }
            }
        }
    }
}

/** Project Gutenberg: Popular and search, 25 books at a time, a book's page on tap. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class GutenbergViewModel(private val sources: NovelBookSources) : ViewModel() {

    data class State(
        val searching: Boolean = false,
        val query: String = "",
        val loading: Boolean = true,
        val loadingMore: Boolean = false,
        val error: Throwable? = null,
        val items: List<Gutenberg.Entry> = emptyList(),
        val next: String? = null,
        val selected: Gutenberg.Entry? = null,
        /** The book's page, once read (summary, language, what it comes as). */
        val detail: BookCard? = null,
        val detailError: Throwable? = null,
        val add: BookAddState = BookAddState(),
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()
    private val _failures = MutableSharedFlow<Throwable>(extraBufferCapacity = 2)
    val failures: SharedFlow<Throwable> = _failures.asSharedFlow()
    private var job: Job? = null

    init {
        reload()
    }

    fun showPopular() {
        if (!_state.value.searching) return
        _state.update { it.copy(searching = false, query = "") }
        reload()
    }

    fun showSearch() {
        if (_state.value.searching) return
        _state.update { it.copy(searching = true, items = emptyList(), loading = false, error = null, next = null) }
    }

    fun search(query: String) {
        _state.update { it.copy(searching = true, query = query) }
        if (query.isNotBlank()) {
            reload()
        } else {
            _state.update {
                it.copy(items = emptyList(), loading = false, next = null)
            }
        }
    }

    fun reload() {
        job?.cancel()
        val current = _state.value
        val url = if (current.searching) Gutenberg.searchUrl(current.query) else Gutenberg.popularUrl()
        _state.update { it.copy(items = emptyList(), loading = true, error = null, next = null) }
        job = viewModelScope.launch {
            try {
                val feed = sources.gutenbergFeed(url)
                _state.update { it.copy(loading = false, items = Gutenberg.entries(feed), next = feed.next) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(loading = false, error = e) }
            }
        }
    }

    fun loadMore() {
        val current = _state.value
        val next = current.next ?: return
        if (current.loading || current.loadingMore || current.error != null) return
        _state.update { it.copy(loadingMore = true) }
        job = viewModelScope.launch {
            try {
                val feed = sources.gutenbergFeed(next)
                _state.update {
                    val known = it.items.mapTo(HashSet()) { e -> e.number }
                    it.copy(
                        loadingMore = false,
                        items = it.items + Gutenberg.entries(feed).filter { e -> known.add(e.number) },
                        next = feed.next?.takeIf { url -> url != next },
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(loadingMore = false, next = null) }
                _failures.tryEmit(e)
            }
        }
    }

    fun select(entry: Gutenberg.Entry?) {
        _state.update { it.copy(selected = entry, detail = null, detailError = null, add = BookAddState()) }
        if (entry == null) return
        viewModelScope.launch {
            val novel = sources.inLibrary(NovelIds.GUTENBERG_SOURCE_ID, entry.number.toString())
            _state.update { if (it.selected == entry) it.copy(add = it.add.copy(novelId = novel?.id)) else it }
            try {
                val book = sources.gutenbergBook(entry.number)
                val format = Opds.pickAcquisition(book.acquisitions)?.second
                val card = BookCard(
                    key = entry.number.toString(),
                    title = book.title,
                    authors = book.authors.map(Gutenberg::displayName),
                    summary = book.summary?.let(Gutenberg::summaryOf),
                    language = book.language,
                    cover = Gutenberg.coverUrl(entry.number),
                    format = format,
                    publication = book,
                )
                _state.update { if (it.selected == entry) it.copy(detail = card) else it }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { if (it.selected == entry) it.copy(detailError = e) else it }
            }
        }
    }

    fun add() {
        val entry = _state.value.selected ?: return
        if (_state.value.add.adding) return
        _state.update { it.copy(add = BookAddState(adding = true)) }
        viewModelScope.launch {
            try {
                val imported = sources.addGutenberg(entry.number)
                _state.update { it.copy(add = BookAddState(novelId = imported.novelId)) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(add = BookAddState(error = e)) }
            }
        }
    }
}
