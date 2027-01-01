package mihon.feature.suggestions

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
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.feature.media.runtime.MediaSourceManager
import shiori.domain.media.repository.MediaRepository
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.library.service.LibraryPreferences

/**
 * An anime title page's Suggestions: From <source> searches the title's own media source, Recommended asks AniList
 * (ANIME) and Jikan's anime endpoints. Movies & TV pages keep their TMDB / Trakt row and have no section.
 */
@AssistedInject
class AnimeSuggestionsViewModel(
    @Assisted private val sourceId: Long,
    @Assisted private val url: String,
    private val manager: MediaSourceManager,
    private val service: SuggestionsService,
    libraryPreferences: LibraryPreferences,
    mediaRepository: MediaRepository,
    preferenceStore: PreferenceStore,
) : ViewModel(), SuggestionsHost {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(sourceId: Long, url: String): AnimeSuggestionsViewModel
    }

    override val kind = SuggestionKind.ANIME
    override val enabled = libraryPreferences.suggestionsEnabled
    override val fromSourceOn = libraryPreferences.suggestionsFromSource
    override val recommendedOn = libraryPreferences.suggestionsRecommended
    override val expanded = libraryPreferences.suggestionsExpanded
    override val englishTitles = libraryPreferences.englishTitles
    override val lastAction = preferenceStore.getString("suggestions_action_anime", SuggestionsHost.ACTION_SOURCE)

    // Titles are added to the library from their own page: no long-press add here.
    override val canAdd = false

    private val mutableSource = MutableStateFlow<RowState<SourceCard>>(RowState.Idle)
    override val source: StateFlow<RowState<SourceCard>> = mutableSource

    private val mutableRecommended = MutableStateFlow<RowState<RecommendedCard>>(RowState.Idle)
    override val recommended: StateFlow<RowState<RecommendedCard>> = mutableRecommended

    private val series = MutableStateFlow<SuggestionsSeries?>(null)

    override val info: StateFlow<SuggestionsInfo?> = series.map { current ->
        current?.let { SuggestionsInfo(sourceId, it.sourceName, searchable = manager.source(sourceId) != null) }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    override val working = MutableStateFlow(false)

    override val library: StateFlow<LibraryMarks> = mediaRepository.getFavoritesAsFlow().map { list ->
        LibraryMarks(
            entries = list.mapTo(HashSet()) { it.sourceId to it.url },
            titles = list.mapTo(HashSet()) { Suggestions.normalise(it.title) },
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), LibraryMarks())

    private val events = Channel<SuggestionsEvent>(Channel.UNLIMITED)
    override val eventFlow: Flow<SuggestionsEvent> = events.receiveAsFlow()

    private val full = SourceFullRows(viewModelScope) {
        val current = series.value
        val host = manager.source(sourceId)
        if (current == null || host == null) return@SourceFullRows null
        SourceFullList(SourceHit(url, current.title, null), current.synonyms) { query, page, filtered ->
            // No filters on a media source: see the row's loader.
            if (!filtered) {
                emptyList()
            } else {
                host.search(query, page).map { SourceHit(it.url, it.title, it.cover) }
            }
        }
    }
    override val fullSource = full.state

    override fun provide(series: SuggestionsSeries) {
        this.series.value = series
    }

    override fun loadVisible() {
        if (series.value == null) return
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
        val current = series.value ?: return
        mutableSource.value = RowState.Loading
        viewModelScope.launch {
            mutableSource.value = try {
                val host = manager.source(sourceId)
                if (host == null) {
                    RowState.Empty
                } else {
                    // A media source has no filters, so the retry without them would repeat the same search.
                    val loader = service.sourceRow { query, filtered ->
                        if (!filtered) emptyList() else host.search(query).map { SourceHit(it.url, it.title, it.cover) }
                    }
                    val cards = loader.load(sourceId.toString(), SourceHit(url, current.title, null), current.synonyms)
                    if (cards.isEmpty()) RowState.Empty else RowState.Loaded(cards)
                }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Anime suggestions from the source failed" }
                RowState.Failed
            }
        }
    }

    private fun loadRecommended(retry: Boolean) {
        val state = mutableRecommended.value
        if (state != RowState.Idle && !(retry && (state == RowState.Failed || state is RowState.Loaded))) return
        val current = series.value ?: return
        mutableRecommended.value = RowState.Loading
        viewModelScope.launch {
            mutableRecommended.value = try {
                val result = service.recommended.load(
                    RecommendedInput(
                        kind = SuggestionKind.ANIME,
                        title = current.title,
                        synonyms = current.synonyms,
                        anilistId = current.anilistId?.toInt(),
                        malId = current.malId?.toInt(),
                    ),
                )
                when {
                    result.items.isNotEmpty() -> RowState.Loaded(result.items, result.failed)
                    result.failed.isNotEmpty() -> RowState.Failed
                    else -> RowState.Empty
                }
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Anime recommendations failed" }
                RowState.Failed
            }
        }
    }

    override fun open(card: SourceCard) {
        events.trySend(SuggestionsEvent.OpenMedia(sourceId, card.url, card.title, card.cover))
    }

    override fun addToLibrary(card: SourceCard) = open(card)

    /** "Open in <source>": the one confident match for the title in the series' own source, else its home page. */
    override fun openInSource(card: RecommendedCard) {
        lastAction.set(SuggestionsHost.ACTION_SOURCE)
        val host = manager.source(sourceId) ?: return
        working.value = true
        viewModelScope.launch {
            try {
                val hits = host.search(card.title)
                val wanted = Suggestions.normalise(card.title)
                val confident = hits.filter {
                    Suggestions.similarity(wanted, Suggestions.normalise(it.title)) >= Suggestions.ANILIST_THRESHOLD
                }
                events.send(
                    confident.singleOrNull()
                        ?.let { SuggestionsEvent.OpenMedia(sourceId, it.url, it.title, it.cover) }
                        ?: SuggestionsEvent.BrowseMediaSource(sourceId),
                )
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                logcat(LogPriority.WARN, e) { "Opening an anime suggestion in its source failed" }
                events.send(SuggestionsEvent.BrowseMediaSource(sourceId))
            } finally {
                working.value = false
            }
        }
    }

    override fun searchAll(card: RecommendedCard) {
        lastAction.set(SuggestionsHost.ACTION_ALL)
        events.trySend(SuggestionsEvent.SearchMedia(card.title))
    }

    override fun searchAll(card: SourceCard) {
        events.trySend(SuggestionsEvent.SearchMedia(card.title))
    }

    override fun view(card: RecommendedCard, provider: Suggestions.Provider) {
        card.providerUrl(provider, SuggestionKind.ANIME)?.let { events.trySend(SuggestionsEvent.OpenUrl(it)) }
    }

    override fun toggleExpanded() = expanded.set(!expanded.get())
}
