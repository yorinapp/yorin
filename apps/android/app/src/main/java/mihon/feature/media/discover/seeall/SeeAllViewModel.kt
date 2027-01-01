package mihon.feature.media.discover.seeall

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
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.media.discover.AniListCatalogClient
import mihon.feature.media.discover.AniListQueries
import mihon.feature.media.discover.CatalogFormat
import mihon.feature.media.discover.CatalogLibrary
import mihon.feature.media.discover.CatalogSeason
import mihon.feature.media.discover.CatalogSort
import mihon.feature.media.discover.DiscoverPreferences
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioCatalog
import mihon.feature.media.stremio.StremioProvider
import mihon.feature.media.stremio.TvDiscoverRows
import mihon.feature.media.tracking.tv.TvRec
import mihon.feature.media.tracking.tv.TvRecommendations
import mihon.feature.media.tracking.tv.TvTrackers
import shiori.domain.media.model.MediaKind
import java.time.LocalDate

/** The See all page of one row: its filter capsules and the posters loaded so far. */
@AssistedInject
class SeeAllViewModel(
    @Assisted private val source: SeeAllSource,
    private val client: AniListCatalogClient,
    private val library: CatalogLibrary,
    private val preferences: DiscoverPreferences,
    private val addons: StremioAddonManager,
    private val provider: StremioProvider,
    private val trackers: TvTrackers,
) : ViewModel() {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(source: SeeAllSource): SeeAllViewModel
    }

    data class State(
        val filters: SeeAllFilters,
        val capsules: List<SeeAllCapsule> = emptyList(),
        /** [mihon.feature.media.discover.CatalogMedia], [mihon.feature.media.stremio.StremioMetaPreview] or [TvRec]. */
        val items: List<Any> = emptyList(),
        val loading: Boolean = true,
        val more: Boolean = true,
        val error: Throwable? = null,
        /** Who the list comes from, under the title and in the error. */
        val sourceName: String = "",
        /** Whether the list is movies and shows, not anime. */
        val moviesAndShows: Boolean = false,
    )

    private val _state = MutableStateFlow(
        State(
            filters = when (source) {
                is SeeAllSource.AniList -> SeeAllFilters.of(source.query)
                else -> SeeAllFilters()
            },
            sourceName = when (source) {
                is SeeAllSource.AniList, is SeeAllSource.Because -> "AniList"
                SeeAllSource.TraktRecommendations -> "Trakt"
                is SeeAllSource.Catalog -> ""
            },
            moviesAndShows = source is SeeAllSource.Catalog || source == SeeAllSource.TraktRecommendations,
        ),
    )
    val state: StateFlow<State> = _state.asStateFlow()

    private var page = 0
    private var job: Job? = null

    /** Set for a [SeeAllSource.Catalog] once its add-on is read. */
    private var addon: InstalledAddon? = null
    private var type = ""
    private var cinemeta = false

    init {
        job = viewModelScope.launch {
            if (source is SeeAllSource.Catalog) {
                if (!attempt { openCatalog(source) }) return@launch
            }
            _state.update { it.copy(capsules = capsules(it.filters)) }
            loadPage()
        }
    }

    /** Called as the last posters come into view. */
    fun loadMore() {
        if (job?.isActive == true || !_state.value.more || _state.value.error != null) return
        job = viewModelScope.launch { loadPage() }
    }

    fun retry() {
        if (job?.isActive == true) return
        _state.update { it.copy(error = null) }
        job = viewModelScope.launch {
            if (source is SeeAllSource.Catalog && addon == null) {
                if (!attempt { openCatalog(source) }) return@launch
                _state.update { it.copy(capsules = capsules(it.filters)) }
            }
            loadPage()
        }
    }

    fun pick(key: SeeAllCapsule.Key, value: String?) {
        val filters = _state.value.filters
        var picked = filters.picking(key, value, exclusive = cinemeta, currentYear = LocalDate.now().year)
        // The other type's catalog may not have this genre.
        if (key == SeeAllCapsule.Key.KIND) {
            val next = catalog(value)
            if (next != null) {
                picked = picked.copy(genre = picked.genre?.takeIf { it in next.genres } ?: requiredGenre(next))
            }
        }
        apply(picked)
    }

    fun clear() {
        val catalog = catalog(_state.value.filters.kind)
        val cleared = _state.value.filters.cleared()
        apply(cleared.copy(genre = catalog?.takeUnless { cinemeta }?.let(::requiredGenre)))
    }

    /** The posters' origin add-on, remembered so its streams are listed first. */
    val originAddon: String? get() = (source as? SeeAllSource.Catalog)?.addonKey

    private fun apply(filters: SeeAllFilters) {
        if (filters == _state.value.filters) return
        job?.cancel()
        page = 0
        _state.update {
            it.copy(
                filters = filters,
                capsules = capsules(filters),
                items = emptyList(),
                loading = true,
                more = true,
                error = null,
            )
        }
        job = viewModelScope.launch { loadPage() }
    }

    private suspend fun attempt(block: suspend () -> Unit): Boolean = try {
        block()
        true
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        _state.update { it.copy(loading = false, error = e) }
        false
    }

    private suspend fun openCatalog(source: SeeAllSource.Catalog) {
        addons.start()
        val installed = addons.addons.filterNotNull().first().firstOrNull { it.key == source.addonKey }
            ?: throw NoSuchElementException("Add-on not installed")
        val catalog = installed.manifest.catalogs.firstOrNull { it.key == source.catalogKey }
            ?: throw NoSuchElementException("Catalog not found")
        addon = installed
        type = catalog.type
        cinemeta = installed.manifest.id == TvDiscoverRows.CINEMETA_ID && catalog.id in CINEMETA_SORTS
        val filters = if (cinemeta) {
            val year = source.genre?.toIntOrNull().takeIf { catalog.id == "year" }
            SeeAllFilters(
                sort = CINEMETA_SORTS.getValue(catalog.id),
                year = year,
                genre = source.genre.takeIf { year == null },
            )
        } else {
            SeeAllFilters(kind = catalog.key, genre = source.genre ?: requiredGenre(catalog))
        }
        _state.update { it.copy(filters = filters, sourceName = installed.name) }
    }

    private fun catalog(key: String?): StremioCatalog? = addon?.manifest?.catalogs?.firstOrNull { it.key == key }

    private fun requiredGenre(catalog: StremioCatalog): String? =
        catalog.genres.firstOrNull().takeIf { catalog.required().any { it.name == "genre" } }

    private fun capsules(filters: SeeAllFilters): List<SeeAllCapsule> {
        val year = LocalDate.now().year
        val selectedYear = filters.decade?.let { "${SeeAllCapsule.DECADE_PREFIX}$it" } ?: filters.year?.toString()
        return when (source) {
            is SeeAllSource.AniList -> listOf(
                SeeAllCapsule(
                    SeeAllCapsule.Key.SORT,
                    filters.sort,
                    ANILIST_SORTS.map { SeeAllCapsule.Option(it.name) },
                    allowsAny = false,
                ),
                SeeAllCapsule(SeeAllCapsule.Key.YEAR, selectedYear, SeeAllCapsule.yearOptions(year, decades = true)),
                SeeAllCapsule(
                    SeeAllCapsule.Key.SEASON,
                    filters.season?.name,
                    CatalogSeason.entries.map { SeeAllCapsule.Option(it.name) },
                ),
                SeeAllCapsule(
                    SeeAllCapsule.Key.FORMAT,
                    filters.format?.name,
                    CatalogFormat.entries.map { SeeAllCapsule.Option(it.name) },
                ),
                SeeAllCapsule(
                    SeeAllCapsule.Key.GENRE,
                    filters.genre,
                    AniListQueries.GENRES.map { SeeAllCapsule.Option(it, it) },
                ),
            )
            is SeeAllSource.Catalog -> if (cinemeta) {
                val supported = SeeAll.capabilities("cinemeta")
                listOf(
                    SeeAllCapsule(
                        SeeAllCapsule.Key.SORT,
                        filters.sort,
                        supported.sorts.map { SeeAllCapsule.Option(it) },
                        allowsAny = false,
                    ),
                    SeeAllCapsule(
                        SeeAllCapsule.Key.YEAR,
                        selectedYear,
                        SeeAllCapsule.yearOptions(year, supported.decade),
                    ),
                    SeeAllCapsule(
                        SeeAllCapsule.Key.GENRE,
                        filters.genre,
                        SeeAll.GENRES.mapNotNull { genre ->
                            genre.cinemeta?.let { SeeAllCapsule.Option(it, genre.label) }
                        },
                    ),
                )
            } else {
                addOnCapsules(filters)
            }
            SeeAllSource.TraktRecommendations, is SeeAllSource.Because -> emptyList()
        }
    }

    /** Any other add-on: the type when it has the catalog for movies and shows, and the genres it takes. */
    private fun addOnCapsules(filters: SeeAllFilters): List<SeeAllCapsule> {
        val installed = addon ?: return emptyList()
        val catalog = catalog(filters.kind) ?: return emptyList()
        val sibling = TvDiscoverRows.sibling(installed, catalog)
        return listOfNotNull(
            sibling?.let {
                SeeAllCapsule(
                    SeeAllCapsule.Key.KIND,
                    catalog.key,
                    listOf(catalog, it).sortedBy { c -> c.type }.map { c -> SeeAllCapsule.Option(c.key, c.type) },
                    allowsAny = false,
                )
            },
            SeeAllCapsule(
                SeeAllCapsule.Key.GENRE,
                filters.genre,
                catalog.genres.map { SeeAllCapsule.Option(it, it) },
                allowsAny = catalog.required().none { it.name == "genre" },
            ).takeIf { catalog.genres.isNotEmpty() },
        )
    }

    private suspend fun loadPage() {
        _state.update { it.copy(loading = true, error = null) }
        attempt {
            val loaded = _state.value.items
            val (found, more) = fetch(_state.value.filters, loaded.size)
            page++
            val all = SeeAll.append(loaded, found, ::idOf)
            _state.update { it.copy(items = all, loading = false, more = more && all.size > loaded.size) }
        }
    }

    /** The next page and whether another may follow. */
    private suspend fun fetch(filters: SeeAllFilters, loaded: Int): Pair<List<Any>, Boolean> = when (source) {
        is SeeAllSource.AniList -> {
            val result = client.browse(filters.toQuery(source.query), page + 1, ANILIST_PAGE)
            result.items to result.hasNextPage
        }
        is SeeAllSource.Catalog -> {
            val installed = checkNotNull(addon)
            val catalog = if (cinemeta) {
                val id = SeeAll.cinemetaCatalogId(filters.sort, filters.year)
                checkNotNull(installed.manifest.catalogs.firstOrNull { it.type == type && it.id == id })
            } else {
                checkNotNull(catalog(filters.kind))
            }
            // For a plain add-on the year is never set, so this is its genre and skip.
            val items = provider.catalog(installed, catalog, SeeAll.cinemetaExtra(filters.year, filters.genre, loaded))
            items to (catalog.supports("skip") && SeeAll.hasMore(0, items.size, page + 1, null))
        }
        SeeAllSource.TraktRecommendations -> traktRecommendations() to false
        is SeeAllSource.Because -> {
            val owned = library.links().inLibrary
            val adult = preferences.adult.get()
            client.recommendations(source.anilistId)
                .filter { it.id !in owned && (adult || !it.isAdult) } to false
        }
    }

    private suspend fun traktRecommendations(): List<TvRec> {
        if (!trackers.traktAccount.isLoggedIn) return emptyList()
        suspend fun list(kind: MediaKind, path: String) = SeeAll.traktUrl("recommendations", path, page = 1)
            ?.let { url -> trackers.trakt.items(url, kind).map(TvRec::from) }
            .orEmpty()
        return TvRecommendations.interleave(list(MediaKind.TV, "show"), list(MediaKind.MOVIE, "movie"))
    }

    private fun idOf(item: Any): Any = when (item) {
        is mihon.feature.media.discover.CatalogMedia -> item.id
        is mihon.feature.media.stremio.StremioMetaPreview -> item.type + item.id
        is TvRec -> "${item.kind}:${item.traktId ?: item.imdbId ?: item.title}"
        else -> item
    }

    private companion object {
        const val ANILIST_PAGE = 30

        /** Cinemeta's catalogs and the sort each one is; the year catalog lists by popularity. */
        val CINEMETA_SORTS = mapOf("top" to "popular", "imdbRating" to "rating", "year" to "popular")

        val ANILIST_SORTS = listOf(
            CatalogSort.POPULARITY_DESC,
            CatalogSort.TRENDING_DESC,
            CatalogSort.SCORE_DESC,
            CatalogSort.START_DATE_DESC,
        )
    }
}
