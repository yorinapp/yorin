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
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.novels.books.BookCatalogClient
import mihon.feature.novels.books.BookCopy
import mihon.feature.novels.books.BookRow
import mihon.feature.novels.books.BookSearchResults
import mihon.feature.novels.books.CatalogBook
import mihon.feature.novels.books.CopyPlace
import mihon.feature.novels.books.FindCopy
import mihon.feature.novels.opds.Gutenberg
import mihon.feature.novels.opds.NovelBookSources

/** One Discover row of Novels Browse: loading, its items, or why not. */
data class DiscoverRow<T>(val items: List<T> = emptyList(), val loading: Boolean = true, val error: Throwable? = null)

/** Browse › Discover: trending light novels (AniList), trending books (Open Library), Project Gutenberg's popular. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class NovelDiscoverViewModel(
    private val catalogs: BookCatalogClient,
    private val sources: NovelBookSources,
) : ViewModel() {

    data class State(
        val lightNovels: DiscoverRow<CatalogBook> = DiscoverRow(),
        val trending: DiscoverRow<CatalogBook> = DiscoverRow(),
        val gutenberg: DiscoverRow<Gutenberg.Entry> = DiscoverRow(),
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()
    private var started = false

    /** Loads the rows once; a row that failed is tried again with [reload]. */
    fun load() {
        if (started) return
        started = true
        reload()
    }

    fun reload() {
        _state.value = State()
        row(BookRow.ANILIST) { rows -> _state.update { it.copy(lightNovels = rows) } }
        row(BookRow.OPEN_LIBRARY) { rows -> _state.update { it.copy(trending = rows) } }
        viewModelScope.launch {
            val row = try {
                DiscoverRow(Gutenberg.entries(sources.gutenbergFeed(Gutenberg.popularUrl())).take(ROW_SIZE), false)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                DiscoverRow(emptyList(), false, e)
            }
            _state.update { it.copy(gutenberg = row) }
        }
    }

    private fun row(which: BookRow, set: (DiscoverRow<CatalogBook>) -> Unit) {
        viewModelScope.launch {
            set(
                try {
                    DiscoverRow(catalogs.discover(which), false)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    DiscoverRow(emptyList(), false, e)
                },
            )
        }
    }

    private companion object {
        const val ROW_SIZE = 18
    }
}

/** The sheet of one catalogue book: its metadata and "Find a copy" across Gutenberg, servers and plugins. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class FindCopyViewModel(private val finder: FindCopy) : ViewModel() {

    enum class Phase { IDLE, LOOKING, DONE }

    data class State(
        val book: CatalogBook? = null,
        val phase: Phase = Phase.IDLE,
        val places: List<CopyPlace> = emptyList(),
        val waiting: Int = 0,
        val copies: List<BookCopy> = emptyList(),
        val failures: List<Pair<CopyPlace, Throwable>> = emptyList(),
        val adding: String? = null,
        val addError: Throwable? = null,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()
    private var job: Job? = null
    private val retries = mutableListOf<Job>()

    fun show(book: CatalogBook) {
        stop()
        _state.value = State(book = book)
        // Opening a book looks for a copy at once; "Look again" runs it a second time.
        find()
    }

    fun dismiss() {
        stop()
        _state.value = State()
    }

    fun find() {
        val book = _state.value.book ?: return
        stop()
        val places = finder.places()
        _state.update { State(book = book, phase = Phase.LOOKING, places = places, waiting = places.size) }
        job = viewModelScope.launch {
            places.forEach { place -> launch { look(place, book) } }
        }
    }

    private fun stop() {
        job?.cancel()
        retries.forEach { it.cancel() }
        retries.clear()
    }

    /** Asks one place again, after it refused or failed; the other answers stay. */
    fun retry(place: CopyPlace) {
        val book = _state.value.book ?: return
        if (_state.value.failures.none { it.first == place }) return
        _state.update { s ->
            s.copy(failures = s.failures.filter { it.first != place }, waiting = s.waiting + 1, phase = Phase.LOOKING)
        }
        retries += viewModelScope.launch { look(place, book) }
    }

    /** The place's plugin site, for a check that names no address of its own. */
    fun siteOf(place: CopyPlace): String? = finder.site(place)

    /** The web view of a check closed: the plugin learns the check was passed, and the place is asked again. */
    fun checkPassed(place: CopyPlace, host: String, userAgent: String?) {
        viewModelScope.launch {
            finder.checkPassed(place, host, userAgent)
            retry(place)
        }
    }

    private suspend fun look(place: CopyPlace, book: CatalogBook) {
        try {
            val found = finder.find(place, book)
            _state.update { it.copy(copies = it.copies + found) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            _state.update { it.copy(failures = it.failures + (place to e)) }
        } finally {
            _state.update { s ->
                val waiting = s.waiting - 1
                s.copy(waiting = waiting, phase = if (waiting <= 0) Phase.DONE else s.phase)
            }
        }
    }

    fun add(copy: BookCopy) {
        val book = _state.value.book ?: return
        if (_state.value.adding != null) return
        _state.update { it.copy(adding = copy.key, addError = null) }
        viewModelScope.launch {
            try {
                val id = finder.add(copy, book)
                _state.update { s ->
                    s.copy(
                        adding = null,
                        copies = s.copies.map {
                            if (it.key ==
                                copy.key
                            ) {
                                it.copy(novelId = id)
                            } else {
                                it
                            }
                        },
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _state.update { it.copy(adding = null, addError = e) }
            }
        }
    }
}

/** What the Search tab's "Books" group shows: the merged catalogue answer. */
data class BookSearchState(
    val loading: Boolean = false,
    val results: BookSearchResults? = null,
    val error: Throwable? = null,
)
