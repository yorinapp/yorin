package mihon.feature.suggestions

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import eu.kanade.domain.manga.interactor.UpdateManga
import eu.kanade.domain.track.interactor.AddTracks
import eu.kanade.tachiyomi.data.track.TrackerManager
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.FilterList
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.category.interactor.GetCategories
import tachiyomi.domain.category.interactor.SetMangaCategories
import tachiyomi.domain.chapter.interactor.SetMangaDefaultChapterFlags
import tachiyomi.domain.library.service.LibraryPreferences
import tachiyomi.domain.manga.interactor.GetLibraryManga
import tachiyomi.domain.manga.interactor.GetManga
import tachiyomi.domain.manga.interactor.NetworkToLocalManga
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.source.service.SourceManager
import tachiyomi.domain.track.interactor.GetTracks
import tachiyomi.source.local.isLocal

/** What the section needs to show: the series' own source, and whether it can be searched at all. */
@Immutable
data class SuggestionsInfo(val sourceId: Long, val sourceName: String, val searchable: Boolean)

/** The titles and source entries in the library, for the In library mark. */
@Immutable
data class LibraryMarks(val entries: Set<Pair<Long, String>> = emptySet(), val titles: Set<String> = emptySet()) {
    fun source(sourceId: Long, card: SourceCard) = (sourceId to card.url) in entries
    fun recommended(card: RecommendedCard) = Suggestions.normalise(card.title) in titles
}

/** The manga series page's Suggestions: both rows, the settings, and what a tap does. */
@AssistedInject
class SuggestionsViewModel(
    @Assisted private val mangaId: Long,
    @AppCoroutineScope private val appScope: CoroutineScope,
    private val getManga: GetManga,
    private val sourceManager: SourceManager,
    private val getTracks: GetTracks,
    private val trackerManager: TrackerManager,
    private val service: SuggestionsService,
    private val libraryPreferences: LibraryPreferences,
    getLibraryManga: GetLibraryManga,
    private val networkToLocalManga: NetworkToLocalManga,
    private val updateManga: UpdateManga,
    private val getCategories: GetCategories,
    private val setMangaCategories: SetMangaCategories,
    private val setMangaDefaultChapterFlags: SetMangaDefaultChapterFlags,
    private val addTracks: AddTracks,
    preferenceStore: PreferenceStore,
) : ViewModel(), SuggestionsHost {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(mangaId: Long): SuggestionsViewModel
    }

    override val kind = KIND

    override val enabled = libraryPreferences.suggestionsEnabled
    override val fromSourceOn = libraryPreferences.suggestionsFromSource
    override val recommendedOn = libraryPreferences.suggestionsRecommended
    override val expanded = libraryPreferences.suggestionsExpanded
    override val englishTitles = libraryPreferences.englishTitles

    /** `source` or `all`: the action of the recommendation sheet the user chose last, per mode. */
    override val lastAction = preferenceStore.getString("suggestions_action_${KIND.key}", SuggestionsHost.ACTION_SOURCE)

    private val mutableSource = MutableStateFlow<RowState<SourceCard>>(RowState.Idle)
    override val source: StateFlow<RowState<SourceCard>> = mutableSource

    private val mutableRecommended = MutableStateFlow<RowState<RecommendedCard>>(RowState.Idle)
    override val recommended: StateFlow<RowState<RecommendedCard>> = mutableRecommended

    private val mutableInfo = MutableStateFlow<SuggestionsInfo?>(null)
    override val info: StateFlow<SuggestionsInfo?> = mutableInfo

    /** A tap's request in flight (opening in the source), so the sheet can show it. */
    override val working = MutableStateFlow(false)

    override val library: StateFlow<LibraryMarks> = getLibraryManga.subscribe().map { list ->
        LibraryMarks(
            entries = list.mapTo(HashSet()) { it.manga.source to it.manga.url },
            titles = list.mapTo(HashSet()) { Suggestions.normalise(it.manga.title) },
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), LibraryMarks())

    private val events = Channel<SuggestionsEvent>(Channel.UNLIMITED)
    override val eventFlow: Flow<SuggestionsEvent> = events.receiveAsFlow()

    private val full = SourceFullRows(viewModelScope) {
        val manga = awaitSeries()
        val source = seriesSource?.takeUnless { manga.isLocal() } ?: return@SourceFullRows null
        SourceFullList(
            series = SourceHit(manga.url, manga.title, manga.thumbnailUrl),
            altTitles = getTracks.await(mangaId).map { it.title },
        ) { query, page, filtered ->
            val filters = if (filtered) source.getFilterList() else FilterList()
            source.getSearchManga(page, query, filters).mangas.map { SourceHit(it.url, it.title, it.thumbnail_url) }
        }
    }
    override val fullSource = full.state

    private var series: Manga? = null
    private var seriesSource: Source? = null

    init {
        viewModelScope.launch {
            val manga = try {
                awaitSeries()
            } catch (e: IllegalStateException) {
                return@launch
            }
            mutableInfo.value = SuggestionsInfo(
                sourceId = manga.source,
                sourceName = seriesSource?.name ?: manga.source.toString(),
                searchable = seriesSource != null && !manga.isLocal(),
            )
        }
    }

    /** Asks for the rows that are on and not yet asked; the section calls it once it is visible. */
    override fun loadVisible() {
        if (fromSourceOn.get()) loadSource(retry = false)
        if (recommendedOn.get()) loadRecommended(retry = false)
    }

    override fun retrySource() = loadSource(retry = true)

    override fun retryRecommended() = loadRecommended(retry = true)

    override fun loadFullSource() = full.load(retry = false)
    override fun loadMoreSource() = full.loadMore()
    override fun retryFullSource() = full.load(retry = true)
    override fun loadRecommendations() = loadRecommended(retry = false)

    private fun loadSource(retry: Boolean) {
        val state = mutableSource.value
        if (state != RowState.Idle && !(retry && state == RowState.Failed)) return
        mutableSource.value = RowState.Loading
        viewModelScope.launch {
            mutableSource.value = try {
                val manga = awaitSeries()
                val source = seriesSource
                if (source == null || manga.isLocal()) {
                    RowState.Empty
                } else {
                    val loader = service.sourceRow { query, filtered ->
                        val filters = if (filtered) source.getFilterList() else FilterList()
                        source.getSearchManga(1, query, filters).mangas
                            .map { SourceHit(it.url, it.title, it.thumbnail_url) }
                    }
                    val cards = loader.load(
                        sourceId = manga.source.toString(),
                        series = SourceHit(manga.url, manga.title, manga.thumbnailUrl),
                        altTitles = getTracks.await(mangaId).map { it.title },
                    )
                    if (cards.isEmpty()) RowState.Empty else RowState.Loaded(cards)
                }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Suggestions from the source failed" }
                RowState.Failed
            }
        }
    }

    private fun loadRecommended(retry: Boolean) {
        val state = mutableRecommended.value
        if (state != RowState.Idle && !(retry && (state == RowState.Failed || state is RowState.Loaded))) return
        mutableRecommended.value = RowState.Loading
        viewModelScope.launch {
            mutableRecommended.value = try {
                val manga = awaitSeries()
                val tracks = getTracks.await(mangaId)
                fun remote(trackerId: Long) = tracks.find { it.trackerId == trackerId }?.remoteId?.toInt()
                val result = service.recommended.load(
                    RecommendedInput(
                        kind = KIND,
                        title = manga.title,
                        synonyms = tracks.map { it.title }.filter { it.isNotBlank() },
                        anilistId = remote(trackerManager.aniList.id),
                        malId = remote(trackerManager.myAnimeList.id),
                        mangaUpdatesId = remote(trackerManager.mangaUpdates.id),
                    ),
                )
                when {
                    result.items.isNotEmpty() -> RowState.Loaded(result.items, result.failed)
                    result.failed.isNotEmpty() -> RowState.Failed
                    else -> RowState.Empty
                }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Recommended suggestions failed" }
                RowState.Failed
            }
        }
    }

    private suspend fun awaitSeries(): Manga {
        val manga = series ?: getManga.await(mangaId) ?: error("Series $mangaId is gone")
        series = manga
        if (seriesSource == null) seriesSource = sourceManager.get(manga.source)
        return manga
    }

    /** A From <source> card's page, in that source. */
    override fun open(card: SourceCard) {
        viewModelScope.launch { events.send(SuggestionsEvent.OpenManga(localManga(card).id)) }
    }

    /** Long press: adds the source's title to the library, with the default category when there is one. */
    override fun addToLibrary(card: SourceCard) {
        viewModelScope.launch {
            try {
                val manga = localManga(card)
                if (manga.favorite) return@launch
                val categories = getCategories.await().filterNot { it.isSystemCategory }
                val defaultId = libraryPreferences.defaultCategory.get().toLong()
                val ids = when {
                    categories.any { it.id == defaultId } -> listOf(defaultId)
                    defaultId == 0L || categories.isEmpty() -> emptyList()
                    else -> {
                        // No default category: the page lets the user choose one.
                        events.send(SuggestionsEvent.OpenManga(manga.id))
                        return@launch
                    }
                }
                val source = seriesSource ?: return@launch
                withContext(Dispatchers.IO) {
                    setMangaDefaultChapterFlags.await(manga)
                    if (!updateManga.awaitUpdateFavorite(manga.id, true)) return@withContext
                    setMangaCategories.await(manga.id, ids)
                    appScope.launch { addTracks.bindEnhancedTrackers(manga, source) }
                }
                events.send(SuggestionsEvent.Added)
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.ERROR, e)
            }
        }
    }

    /** "Open in <source>": the best match for the title in the series' own source, else that source's results. */
    override fun openInSource(card: RecommendedCard) {
        lastAction.set(SuggestionsHost.ACTION_SOURCE)
        val source = seriesSource ?: return
        working.value = true
        viewModelScope.launch {
            try {
                val hits = source.getSearchManga(1, card.title, source.getFilterList()).mangas
                    .ifEmpty { source.getSearchManga(1, card.title, FilterList()).mangas }
                val wanted = Suggestions.normalise(card.title)
                val confident = hits.map { it to Suggestions.similarity(wanted, Suggestions.normalise(it.title)) }
                    .filter { it.second >= Suggestions.ANILIST_THRESHOLD }
                val best = confident.maxByOrNull { it.second }?.first
                if (best != null && confident.size == 1) {
                    val local = localManga(SourceCard(best.url, best.title, best.thumbnail_url))
                    events.send(SuggestionsEvent.OpenManga(local.id))
                } else {
                    events.send(SuggestionsEvent.BrowseSource(source.id, card.title))
                }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Opening a suggestion in its source failed" }
                events.send(SuggestionsEvent.BrowseSource(source.id, card.title))
            } finally {
                working.value = false
            }
        }
    }

    /** "Search all sources". */
    override fun searchAll(card: RecommendedCard) {
        lastAction.set(SuggestionsHost.ACTION_ALL)
        events.trySend(SuggestionsEvent.Search(card.title))
    }

    /** Long press on a From <source> card: search every source for its title. */
    override fun searchAll(card: SourceCard) {
        events.trySend(SuggestionsEvent.Search(card.title))
    }

    override fun view(card: RecommendedCard, provider: Suggestions.Provider) {
        card.providerUrl(provider, KIND)?.let { events.trySend(SuggestionsEvent.OpenUrl(it)) }
    }

    override fun toggleExpanded() = expanded.set(!expanded.get())

    private suspend fun localManga(card: SourceCard): Manga = withContext(Dispatchers.IO) {
        val manga = awaitSeries()
        networkToLocalManga(
            Manga.create().copy(source = manga.source, url = card.url, title = card.title, thumbnailUrl = card.cover),
        )
    }

    companion object {
        val KIND = SuggestionKind.MANGA
    }
}
