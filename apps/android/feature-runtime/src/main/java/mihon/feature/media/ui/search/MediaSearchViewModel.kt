package mihon.feature.media.ui.search

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.domain.source.service.SourcePreferences
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.discover.AniListCatalogClient
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.CatalogQuery
import mihon.feature.media.discover.CatalogSort
import mihon.feature.media.discover.DiscoverPreferences
import mihon.feature.media.discover.Loadable
import mihon.feature.media.runtime.MediaItem
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioMetaPreview
import mihon.feature.media.stremio.StremioProvider
import mihon.feature.media.stremio.StremioSearchSection
import mihon.feature.media.stremio.TvDiscoverRows
import mihon.feature.media.stremio.TvRow
import mihon.feature.media.ui.MediaPreferences
import mihon.feature.novels.NovelFiles
import mihon.feature.novels.NovelSync
import mihon.feature.novels.books.BookCatalogClient
import mihon.feature.novels.books.CatalogBook
import mihon.feature.novels.runtime.NovelItem
import mihon.feature.novels.runtime.NovelLanguages
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.sources.LanguageGroups
import shiori.domain.media.model.Media
import shiori.domain.media.repository.MediaRepository
import shiori.domain.novel.model.Novel
import shiori.domain.novel.repository.NovelRepository
import tachiyomi.domain.library.service.LibraryPreferences
import tachiyomi.domain.manga.interactor.GetFavorites
import tachiyomi.domain.manga.model.Manga
import java.io.File
import java.time.LocalDate

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class MediaSearchViewModel(
    private val manager: MediaSourceManager,
    private val catalog: AniListCatalogClient,
    private val discoverPreferences: DiscoverPreferences,
    private val libraryPreferences: LibraryPreferences,
    private val mediaRepository: MediaRepository,
    private val getFavorites: GetFavorites,
    private val novelRepository: NovelRepository,
    private val novelSources: NovelSourceManager,
    private val novelSync: NovelSync,
    private val novelFiles: NovelFiles,
    private val bookCatalogs: BookCatalogClient,
    private val stremio: StremioProvider,
    private val addons: StremioAddonManager,
    private val addonTypes: CloudStreamAddonTypes,
    private val sourcePreferences: SourcePreferences,
    mediaPreferences: MediaPreferences,
) : ViewModel() {

    /** A Popular movies or Popular TV shows row: the add-on catalog it shows, for See all. */
    data class PopularCatalog(val addonKey: String, val catalogKey: String, val items: List<StremioMetaPreview>)

    /** The rows shown before typing: Popular movies and TV shows from an add-on catalog, Popular anime from AniList. */
    data class Popular(
        val rows: Map<SearchSection, Loadable<PopularCatalog>> = emptyMap(),
        val anime: Loadable<List<CatalogMedia>>? = null,
        val animeQuery: CatalogQuery = CatalogQuery(CatalogSort.TRENDING_DESC),
        val englishTitles: Boolean = false,
    )

    private val _popular = MutableStateFlow(Popular())
    val popular: StateFlow<Popular> = _popular.asStateFlow()

    /** Loads the popular rows of [sections] not loaded yet: Cinemeta's top movies and shows, AniList's trending. */
    fun loadPopular(sections: List<SearchSection>) {
        val current = _popular.value
        if (SearchSection.ANIME in sections && current.anime == null) {
            val query = CatalogQuery(CatalogSort.TRENDING_DESC, adult = discoverPreferences.adult.get())
            _popular.update {
                it.copy(
                    anime = Loadable.Loading,
                    animeQuery = query,
                    englishTitles = libraryPreferences.englishTitles.get(),
                )
            }
            viewModelScope.launch {
                val result = loadable { catalog.browse(query, 1, POPULAR_SIZE).items }
                _popular.update { it.copy(anime = result) }
            }
        }
        val stremioSections = sections.filter { it != SearchSection.ANIME && it !in current.rows }
        if (stremioSections.isEmpty()) return
        _popular.update { popular ->
            popular.copy(rows = popular.rows + stremioSections.map { it to Loadable.Loading })
        }
        viewModelScope.launch {
            addons.start()
            val rows = TvDiscoverRows.catalogRows(addons.addons.value.orEmpty(), LocalDate.now().year)
            stremioSections.forEach { section ->
                val fixed = if (section == SearchSection.MOVIES) TvRow.POPULAR_MOVIES else TvRow.POPULAR_SERIES
                // Without Cinemeta, the first add-on catalog of the type stands in.
                val row = rows.firstOrNull { it.fixed == fixed }
                    ?: rows.firstOrNull { it.fixed == null && it.catalog.type == fixed.type }
                launch {
                    val result: Loadable<PopularCatalog> = if (row == null) {
                        Loadable.Failed(NoSuchElementException())
                    } else {
                        loadable {
                            PopularCatalog(
                                row.addon.key,
                                row.catalog.key,
                                stremio.catalog(row.addon, row.catalog, row.extra).take(POPULAR_SIZE),
                            )
                        }
                    }
                    _popular.update { it.copy(rows = it.rows + (section to result)) }
                }
            }
        }
    }

    private suspend fun <T> loadable(load: suspend () -> T): Loadable<T> = try {
        Loadable.Ready(load())
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Loadable.Failed(e)
    }

    /**
     * A library title matching the query: a show, movie or anime ([media]), a manga ([manga]) or a novel or book
     * ([novel], with its [novelCover]).
     */
    data class LibraryHit(
        val section: SearchSection,
        val media: Media? = null,
        val manga: Manga? = null,
        val novel: Novel? = null,
        val novelCover: String? = null,
    ) {
        val key: String
            get() = media?.let { "media:${it.id}" } ?: novel?.let { "novel:${it.id}" } ?: "manga:${manga?.id}"
        val title: String get() = media?.title ?: novel?.title ?: manga?.title.orEmpty()
        val cover: String? get() = media?.thumbnailUrl ?: novelCover ?: manga?.thumbnailUrl
    }

    /** A plugin novel found by the query, with the plugin it came from. */
    data class NovelResult(val sourceId: Long, val item: NovelItem)

    private val historyPreference = mediaPreferences.searchHistory

    /** Recent searches, newest first. */
    val history: StateFlow<List<String>> = historyPreference.changes()
        .map(SearchHistory::decode)
        .stateIn(viewModelScope, SharingStarted.Eagerly, SearchHistory.decode(historyPreference.get()))

    fun record(query: String) = historyPreference.set(SearchHistory.encode(SearchHistory.add(history.value, query)))

    fun forget(query: String) = historyPreference.set(SearchHistory.encode(SearchHistory.remove(history.value, query)))

    fun clearHistory() = historyPreference.set("")

    /** Whether searches also ask the Movies & TV add-ons' catalogs (the All and Movies & TV scopes, TV). */
    var includeMovies: Boolean = false

    /** Whether searches ask the anime CloudStream extensions' catalogs (the Anime scope; `CloudStreamModes`). */
    var includeAnimeAddons: Boolean = false

    /** Whether searches also ask the installed novel plugins and the novel library (the All scope, Novels on). */
    var includeNovels: Boolean = false
    private var novelsSearched = false
    private var moviesSearched = false
    private var animeAddonsSearched = false

    /** One source's results; [error] is the message to show instead. */
    data class SourceResult(
        val sourceId: Long,
        val name: String,
        val loading: Boolean = true,
        val items: List<MediaItem> = emptyList(),
        val error: Throwable? = null,
    )

    data class State(
        val query: String = "",
        val results: List<SourceResult> = emptyList(),
        val searched: Boolean = false,
        /** The best title match across sources, shown first when AniList has none. */
        val topMatch: Pair<Long, MediaItem>? = null,
        /** AniList's results for the query: the "Catalog" row above the sources; null while loading. */
        val catalog: List<CatalogMedia>? = null,
        val englishTitles: Boolean = false,
        /** Library titles matching the query, best first. */
        val library: List<LibraryHit> = emptyList(),
        /** The add-on catalogs' results; null while loading or when [includeMovies] is off. */
        val stremio: List<Pair<StremioSearchSection, List<StremioMetaPreview>>>? = null,
        /** The CloudStream extensions' types by add-on key, for their results' sections. */
        val addonTypes: Map<String, List<String>> = emptyMap(),
        /** The first results of each novel plugin, when [includeNovels] is on. */
        val novels: List<NovelResult> = emptyList(),
        /** Books from the catalogues (Open Library, Google Books, AniList light novels), when [includeNovels] is on. */
        val books: List<CatalogBook> = emptyList(),
    ) {
        /** The add-ons' results merged into Movies and TV shows (and Anime, for anime catalogs). */
        val stremioByType: List<Pair<SearchSection, List<StremioMetaPreview>>>
            get() = SearchSections.group(
                stremio.orEmpty().mapNotNull { (section, items) ->
                    SearchSections.ofAddonCatalog(section.catalog.type, addonTypes[section.addon.key])
                        ?.let { it to items }
                },
            ) { it.id }
    }

    /** The first results of every installed novel plugin; a plugin that fails is left out. */
    private suspend fun searchNovelPlugins(text: String) = coroutineScope {
        novelSources.installed().valid.filter { shows(NovelLanguages.code(it.lang)) }.map { plugin ->
            async {
                val found = try {
                    SearchTimeout.run {
                        novelSources.plugin(plugin.sourceId).searchNovels(text, 1)
                    }.take(NOVELS_PER_PLUGIN)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    emptyList()
                }
                _state.update { state ->
                    state.copy(novels = state.novels + found.map { NovelResult(plugin.sourceId, it) })
                }
            }
        }.awaitAll()
    }

    private fun shows(lang: String) = LanguageGroups.shows(
        lang,
        sourcePreferences.enabledLanguages.get(),
        sourcePreferences.showEveryLanguage.get(),
    )

    /** Stores a plugin novel found by search and returns its id, to open its title page. */
    suspend fun openNovel(result: NovelResult): Long = novelSync.open(result.sourceId, result.item).id

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()
    private var job: Job? = null
    private var typingJob: Job? = null
    private var searchedQuery: String? = null

    /** As-you-type: searches once typing pauses. */
    fun setQuery(query: String) {
        _state.update { it.copy(query = query) }
        typingJob?.cancel()
        if (query.isBlank()) return search("")
        typingJob = viewModelScope.launch {
            delay(MediaSearchRanking.SEARCH_DEBOUNCE_MS)
            search(query)
        }
    }

    fun search(query: String) {
        typingJob?.cancel()
        // The same query again only searches again when the add-ons now take part and didn't before.
        if (query.isNotBlank() && query.trim() == searchedQuery && (!includeMovies || moviesSearched) &&
            (!includeAnimeAddons || animeAddonsSearched) && (!includeNovels || novelsSearched)
        ) {
            return
        }
        moviesSearched = includeMovies
        animeAddonsSearched = includeAnimeAddons
        novelsSearched = includeNovels
        job?.cancel()
        if (query.isBlank()) {
            searchedQuery = null
            _state.value = State()
            return
        }
        searchedQuery = query.trim()
        job = viewModelScope.launch {
            _state.value = State(query, searched = true, englishTitles = libraryPreferences.englishTitles.get())
            launch {
                val text = query.trim()
                val media = mediaRepository.getFavorites().map {
                    LibraryHit(SearchSections.ofKind(it.kind), media = it)
                }
                val manga = getFavorites.await().map { LibraryHit(SearchSection.MANGA, manga = it) }
                val novels = if (includeNovels) {
                    novelRepository.getLibrary().map { it.novel }.map { novel ->
                        val cover = novelFiles.cover(novel)
                        LibraryHit(
                            SearchSection.NOVELS,
                            novel = novel,
                            novelCover = (cover as? File)?.absolutePath ?: cover as? String,
                        )
                    }
                } else {
                    emptyList()
                }
                _state.update {
                    it.copy(library = SearchSections.rankLibrary(text, media + manga + novels) { hit -> hit.title })
                }
            }
            if (includeNovels) {
                launch { searchNovelPlugins(query.trim()) }
                launch {
                    // Catalogue failures just leave the group out.
                    val books = try {
                        SearchTimeout.run { bookCatalogs.search(query.trim()) }.books
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        emptyList()
                    }
                    _state.update { it.copy(books = books) }
                }
            }
            if (includeMovies || includeAnimeAddons) {
                val types = addonTypes.types.value
                // The Anime scope asks only the CloudStream extensions that serve anime
                val only: ((InstalledAddon) -> Boolean)? = if (includeMovies) {
                    null
                } else {
                    { CloudStreamAddonTypes.modes(types, it.key)?.anime == true }
                }
                launch {
                    val found = try {
                        SearchTimeout.run { stremio.search(query.trim(), only) }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        emptyList()
                    }
                    _state.update { it.copy(stremio = found, addonTypes = types) }
                }
            }
            launch {
                val found = try {
                    SearchTimeout.run { catalog.search(query.trim(), discoverPreferences.adult.get()) }
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    emptyList()
                }
                _state.update { it.copy(catalog = found) }
            }
            manager.start()
            val sources = manager.installed.value.orEmpty().values.filter { shows(it.entry.lang) }
                .sortedBy { it.entry.name.lowercase() }
            _state.update { state -> state.copy(results = sources.map { SourceResult(it.id, it.entry.name) }) }
            sources.map { source ->
                async {
                    val result = try {
                        SourceResult(
                            source.id,
                            source.entry.name,
                            loading = false,
                            items = SearchTimeout.run { source.host.search(query.trim()) },
                        )
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        SourceResult(source.id, source.entry.name, loading = false, error = e)
                    }
                    _state.update { state ->
                        val results = state.results.map { if (it.sourceId == source.id) result else it }
                        state.copy(
                            results = MediaSearchRanking.order(results),
                            topMatch = MediaSearchRanking.topMatch(query, results.map { it.sourceId to it.items }),
                        )
                    }
                }
            }
        }
    }
}

object MediaSearchRanking {

    /** 3 for the exact title, 2 for a prefix, 1 for containing the query, else 0. */
    fun score(query: String, title: String): Int {
        val q = query.trim().lowercase()
        val t = title.trim().lowercase()
        return when {
            q.isEmpty() -> 0
            t == q -> 3
            t.startsWith(q) -> 2
            q in t -> 1
            else -> 0
        }
    }

    /** The best-scoring item (earlier sources and results win ties), or null when nothing contains the query. */
    fun topMatch(query: String, results: List<Pair<Long, List<MediaItem>>>): Pair<Long, MediaItem>? =
        results.flatMap { (sourceId, items) -> items.map { sourceId to it } }
            .maxByOrNull { score(query, it.second.title) }
            ?.takeIf { score(query, it.second.title) > 0 }

    /** Sources with results first, then still loading, then empty or failed; otherwise in name order. */
    fun order(results: List<MediaSearchViewModel.SourceResult>) = results.sortedBy {
        when {
            it.items.isNotEmpty() -> 0
            it.loading -> 1
            else -> 2
        }
    }

    const val SEARCH_DEBOUNCE_MS = 600L
}

/** Posters in a popular row before See all. */
private const val POPULAR_SIZE = 20

/** The Novels row likewise takes the first few of every plugin. */
private const val NOVELS_PER_PLUGIN = 4
