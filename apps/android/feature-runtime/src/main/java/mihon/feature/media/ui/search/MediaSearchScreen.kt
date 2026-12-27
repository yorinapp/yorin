package mihon.feature.media.ui.search

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.browse.components.GlobalSearchCardRow
import eu.kanade.presentation.browse.components.GlobalSearchErrorResultItem
import eu.kanade.presentation.browse.components.GlobalSearchLoadingResultItem
import eu.kanade.presentation.browse.components.GlobalSearchResultItem
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceScreen
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchViewModel
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SearchItemResult
import eu.kanade.tachiyomi.util.system.LocaleHelper
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.app.di.appGraph
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.anilist.catalogFacts
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.Loadable
import mihon.feature.media.discover.seeall.SeeAllScreen
import mihon.feature.media.discover.seeall.SeeAllSource
import mihon.feature.media.discover.ui.openCatalogTitle
import mihon.feature.media.runtime.MediaItem
import mihon.feature.media.stremio.ui.StremioSearchResults
import mihon.feature.media.ui.MediaCarouselPoster
import mihon.feature.media.ui.browse.itemSubtitle
import mihon.feature.media.ui.mediaErrorMessage
import mihon.feature.novels.books.CatalogBook
import mihon.feature.novels.ui.BookMetadataSheet
import mihon.feature.novels.ui.FindCopyViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.TravelExplore
import shiori.domain.media.model.MediaSources
import tachiyomi.core.common.util.system.logcat
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/**
 * The Search tab outside the Manga scope, split by type as in Stremio: In your library, Movies, TV shows, Anime and
 * Manga rows (each with See all), then each source's own row. Movies & TV searches the add-ons' catalogs only. With
 * no query it lists the recent searches, then the scope's popular rows (Popular movies, TV shows, anime).
 */
@Composable
fun MediaSearchScreen(scope: SearchScopeState) {
    val navigator = LocalNavigator.currentOrThrow
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    val viewModel = metroViewModel<MediaSearchViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val history by viewModel.history.collectAsStateWithLifecycle()
    val withManga = SearchScopes.includesManga(scope.scope)
    val movies = scope.scope == SearchScope.MOVIES_TV
    viewModel.includeMovies = scope.scope == SearchScope.ALL || movies
    viewModel.includeAnimeAddons = scope.scope == SearchScope.ANIME
    val novelsOn by LocalContext.current.appGraph.mediaPreferences.novelsEnabled.collectAsState()
    viewModel.includeNovels = scope.scope == SearchScope.ALL && novelsOn
    val coroutines = rememberCoroutineScope()
    val manga = if (withManga) {
        assistedMetroViewModel<GlobalSearchViewModel, GlobalSearchViewModel.Factory> {
            create(initialQuery = "", initialExtensionFilter = null)
        }
    } else {
        null
    }
    val mangaState = manga?.state?.collectAsStateWithLifecycle()?.value
    val query = scope.query
    var expanded by rememberSaveable(scope.scope) { mutableStateOf<SearchSection?>(null) }
    LaunchedEffect(scope.scope, scope.submitted) {
        // Coming from another scope with a query: search it here too.
        if (query.isNotBlank()) {
            viewModel.setQuery(query)
            viewModel.search(query)
            manga?.updateSearchQuery(query)
            manga?.search()
        }
    }
    if (manga != null) {
        // Manga sources search as you type here too, once typing pauses.
        LaunchedEffect(query) {
            if (query.isBlank()) return@LaunchedEffect
            delay(MediaSearchRanking.SEARCH_DEBOUNCE_MS)
            manga.search()
        }
    }
    // A search the user looked at goes to the recent searches when they leave for a result (or another tab).
    val latestQuery by rememberUpdatedState(state.query.takeIf { state.searched })
    DisposableEffect(viewModel) { onDispose { latestQuery?.let(viewModel::record) } }
    val onQueryChange: (String) -> Unit = {
        scope.query = it
        expanded = null
        viewModel.setQuery(it)
        manga?.updateSearchQuery(it)
    }
    val onSearch: (String) -> Unit = {
        viewModel.record(it)
        viewModel.search(it)
        manga?.search()
    }
    val runRecent: (String) -> Unit = {
        onQueryChange(it)
        onSearch(it)
    }
    val copies = metroViewModel<FindCopyViewModel>()
    val copyState by copies.state.collectAsStateWithLifecycle()
    val sections = searchCards(state, scope.scope, mangaState?.filteredItems, copies::show) { result ->
        coroutines.launch {
            val id = try {
                viewModel.openNovel(result)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e)
                return@launch
            }
            appNavigator.push(Route.NovelDetail(id))
        }
    }
    val popular by viewModel.popular.collectAsStateWithLifecycle()
    val hidden by LocalContext.current.appGraph.mediaPreferences.hiddenModes.collectAsState()
    val popularSections = SearchScopes.popular(scope.scope, hidden)
    LaunchedEffect(popularSections) { viewModel.loadPopular(popularSections) }
    val popularRows = popularCards(popular, popularSections, navigator)

    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.action_search),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                bottomContent = {
                    Column(Modifier.padding(bottom = 6.dp)) {
                        IosSearchField(
                            query = query,
                            onQueryChange = onQueryChange,
                            placeholder = stringResource(
                                when {
                                    movies -> MR.strings.stremio_search_placeholder
                                    withManga -> MR.strings.search_all_sources_hint
                                    else -> MR.strings.media_search_anime
                                },
                            ),
                            onSearch = onSearch,
                        )
                        SearchScopeChips(scope)
                    }
                },
            )
        },
    ) { padding ->
        val listPadding = PaddingValues(
            top = padding.calculateTopPadding(),
            bottom = padding.calculateBottomPadding() + 16.dp,
        )
        val open = expanded?.let { section -> sections.firstOrNull { it.first == section } }
        when {
            query.isBlank() && (history.isNotEmpty() || popularRows.isNotEmpty()) -> LazyColumn(
                contentPadding = listPadding,
            ) {
                searchHistory(
                    history,
                    onPick = runRecent,
                    onRemove = viewModel::forget,
                    onClear = viewModel::clearHistory,
                )
                popularRows.forEach { row -> popularRow(row.section, row.cards, row.onSeeAll) }
            }
            !state.searched -> EmptyScreen(
                message = stringResource(
                    when {
                        movies -> MR.strings.stremio_search_hint
                        withManga -> MR.strings.search_scope_all_hint
                        else -> MR.strings.media_search_hint
                    },
                ),
                icon = MaterialSymbols.Rounded.TravelExplore,
                modifier = Modifier.padding(padding),
            )
            open != null -> SearchSectionGrid(open.first, open.second, listPadding) { expanded = null }
            movies -> StremioSearchResults(state, sections, listPadding) { expanded = it }
            else -> LazyColumn(contentPadding = listPadding) {
                val catalog = state.catalog
                sections.forEach { (section, cards) ->
                    if (section != SearchSection.ANIME) searchSection(section, cards) { expanded = it }
                }
                if (catalog == null || catalog.isNotEmpty()) {
                    item(key = "catalog") { CatalogRow(catalog, state.englishTitles, withManga) { expanded = it } }
                } else {
                    state.topMatch?.let { (sourceId, item) ->
                        item(key = "top") {
                            SourceTopMatch(sourceId, item, state.results.firstOrNull { it.sourceId == sourceId }?.name)
                        }
                    }
                }
                items(state.results, key = { it.sourceId }) { result ->
                    SourceResults(result, title = if (withManga) "${result.name} · ${animeLabel()}" else result.name)
                }
                mangaState?.filteredItems?.forEach { (source, result) ->
                    item(key = "manga-${source.id}") {
                        GlobalSearchResultItem(
                            title = source.name,
                            subtitle = LocaleHelper.getLocalizedDisplayName(source.lang),
                            onClick = { navigator.push(BrowseSourceScreen(source.id, query)) },
                        ) {
                            when (result) {
                                SearchItemResult.Loading -> GlobalSearchLoadingResultItem()
                                is SearchItemResult.Success -> GlobalSearchCardRow(
                                    titles = result.result,
                                    getManga = { manga!!.getManga(it) },
                                    onClick = { appNavigator.push(Route.MangaDetail(it.id, true)) },
                                    onLongClick = { appNavigator.push(Route.MangaDetail(it.id, true)) },
                                )
                                is SearchItemResult.Error -> GlobalSearchErrorResultItem(result.throwable.message)
                            }
                        }
                    }
                }
            }
        }
    }
    BookMetadataSheet(
        state = copyState,
        onFind = copies::find,
        onAdd = copies::add,
        onOpen = { id ->
            copies.dismiss()
            appNavigator.push(Route.NovelDetail(id))
        },
        onDismiss = copies::dismiss,
        onRetry = copies::retry,
        siteOf = copies::siteOf,
        onCheckPassed = copies::checkPassed,
    )
}

private class PopularRowCards(val section: SearchSection, val cards: List<SearchCard>?, val onSeeAll: () -> Unit)

/** The popular rows of [sections] that are loading or have titles, in order; rows that failed are left out. */
@Composable
private fun popularCards(
    popular: MediaSearchViewModel.Popular,
    sections: List<SearchSection>,
    navigator: Navigator,
): List<PopularRowCards> = sections.mapNotNull { section ->
    val title = popularLabel(section)
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    if (section == SearchSection.ANIME) {
        val cards = when (val anime = popular.anime) {
            null, Loadable.Loading -> null
            is Loadable.Ready -> anime.value.map { media ->
                val name = AniListAnimeProvider.displayTitle(media, popular.englishTitles)
                SearchCard("popular-anilist-${media.id}", name, media.cover, catalogFacts(media)) {
                    appNavigator.openCatalogTitle(media, popular.englishTitles)
                }
            }.ifEmpty { return@mapNotNull null }
            is Loadable.Failed -> return@mapNotNull null
        }
        PopularRowCards(section, cards) {
            navigator.push(SeeAllScreen(title, SeeAllSource.AniList(popular.animeQuery)))
        }
    } else {
        when (val row = popular.rows[section]) {
            null, Loadable.Loading -> PopularRowCards(section, null) {}
            is Loadable.Failed -> null
            is Loadable.Ready -> {
                val catalog = row.value
                val cards = catalog.items.map { item ->
                    SearchCard("popular-stremio-${item.type}-${item.id}", item.name, item.poster, item.releaseInfo) {
                        appNavigator.push(
                            Route.MediaDetail(MediaSources.STREMIO_ID, item.ref.url, item.name, item.poster),
                        )
                    }
                }
                if (cards.isEmpty()) {
                    null
                } else {
                    PopularRowCards(section, cards) {
                        val source = SeeAllSource.Catalog(catalog.addonKey, catalog.catalogKey)
                        navigator.push(SeeAllScreen(title, source))
                    }
                }
            }
        }
    }
}

/**
 * The type sections for [scope]: library matches of its kinds, the add-ons' Movies and TV shows, AniList's anime
 * (shown by [CatalogRow], here for See all) and the first results of the manga sources.
 */
@Composable
private fun searchCards(
    state: MediaSearchViewModel.State,
    scope: SearchScope,
    manga: Map<Source, SearchItemResult>?,
    openBook: (CatalogBook) -> Unit,
    openNovel: (MediaSearchViewModel.NovelResult) -> Unit,
): List<Pair<SearchSection, List<SearchCard>>> {
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    val kinds = SearchScopes.sections(scope)
    val library = state.library.filter { it.section in kinds }.map { hit ->
        SearchCard("lib-${hit.key}", hit.title, hit.cover, hit.section.label()) {
            val media = hit.media
            val novel = hit.novel
            if (novel != null) {
                appNavigator.push(Route.NovelDetail(novel.id))
            } else if (media != null) {
                appNavigator.push(Route.MediaDetail(media.sourceId, media.url, media.title, media.thumbnailUrl))
            } else {
                hit.manga?.let { appNavigator.push(Route.MangaDetail(it.id, true)) }
            }
        }
    }
    val stremio = state.stremioByType.filter { it.first in kinds }.map { (section, items) ->
        section to items.map { item ->
            SearchCard("stremio-${item.type}-${item.id}", item.name, item.poster, item.releaseInfo) {
                appNavigator.push(Route.MediaDetail(MediaSources.STREMIO_ID, item.ref.url, item.name, item.poster))
            }
        }
    }
    val anime = state.catalog.orEmpty().takeIf { SearchSection.ANIME in kinds }.orEmpty().map { media ->
        val title = AniListAnimeProvider.displayTitle(media, state.englishTitles)
        SearchCard("anilist-${media.id}", title, media.cover, catalogFacts(media)) {
            appNavigator.openCatalogTitle(media, state.englishTitles)
        }
    }
    val mangaCards = manga.orEmpty().values.filterIsInstance<SearchItemResult.Success>()
        .takeIf { SearchSection.MANGA in kinds }.orEmpty()
        .flatMap { it.result.take(MANGA_PER_SOURCE) }
        .map { item ->
            SearchCard("manga-${item.id}", item.title, item.thumbnailUrl) {
                appNavigator.push(Route.MangaDetail(item.id, true))
            }
        }
    val novels = state.novels.takeIf { SearchSection.NOVELS in kinds }.orEmpty().map { result ->
        SearchCard("novel-${result.sourceId}-${result.item.path}", result.item.name, result.item.cover) {
            openNovel(result)
        }
    }
    val books = state.books.takeIf { SearchSection.BOOKS in kinds }.orEmpty().map { book ->
        SearchCard(
            "book-${book.anilist ?: book.openLibrary ?: book.title}",
            book.title,
            book.coverUrl,
            listOfNotNull(book.authors.firstOrNull(), book.year?.toString()).joinToString(" · ").ifEmpty { null },
        ) { openBook(book) }
    }
    return SearchSections.group(
        listOf(SearchSection.LIBRARY to library) + stremio +
            listOf(
                SearchSection.ANIME to anime,
                SearchSection.MANGA to mangaCards,
                SearchSection.NOVELS to novels,
                SearchSection.BOOKS to books,
            ),
    ) { it.key }
}

/** The manga row takes the first few of every source, so one source doesn't fill it. */
private const val MANGA_PER_SOURCE = 4

@Composable
private fun animeLabel() = stringResource(MR.strings.media_mode_anime)

/**
 * AniList's results: opening one gives its AniList-backed page, whose streams come from the Stremio add-ons on for
 * anime and every anime source that has the title.
 */
@Composable
private fun CatalogRow(
    items: List<CatalogMedia>?,
    english: Boolean,
    asAnimeSection: Boolean,
    onSeeAll: (SearchSection) -> Unit,
) {
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    Column(Modifier.padding(top = 8.dp)) {
        // With other types around (All) it is the Anime section; alone it is AniList's catalog above the sources.
        GroupedSectionHeader(
            if (asAnimeSection) SearchSection.ANIME.label() else stringResource(MR.strings.media_search_catalog),
            trailing = if (!items.isNullOrEmpty()) {
                {
                    TextButton(onClick = {
                        onSeeAll(SearchSection.ANIME)
                    }) { Text(stringResource(MR.strings.media_see_all)) }
                }
            } else {
                null
            },
        )
        if (items == null) {
            Box(Modifier.fillMaxWidth().height(80.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
            return@Column
        }
        LazyRow(
            contentPadding = PaddingValues(horizontal = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            items(items, key = { it.id }) { media ->
                val title = AniListAnimeProvider.displayTitle(media, english)
                MediaCarouselPoster(
                    title = title,
                    cover = media.cover,
                    subtitle = catalogFacts(media),
                    onClick = {
                        appNavigator.openCatalogTitle(media, english)
                    },
                )
            }
        }
    }
}

@Composable
private fun SourceTopMatch(sourceId: Long, item: MediaItem, sourceName: String?) {
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    val open = { appNavigator.push(Route.MediaDetail(sourceId, item.url, item.title, item.cover)) }
    Column(Modifier.padding(top = 8.dp)) {
        GroupedSectionHeader(stringResource(MR.strings.media_top_match))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable(onClick = open)
                .padding(horizontal = 16.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MediaCarouselPoster(title = "", cover = item.cover, subtitle = null, onClick = open)
            Column(Modifier.padding(start = 12.dp).weight(1f)) {
                Text(item.title, style = MaterialTheme.typography.titleMedium)
                Text(
                    listOfNotNull(sourceName, itemSubtitle(item)).joinToString(" · "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun SourceResults(result: MediaSearchViewModel.SourceResult, title: String) {
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    val context = LocalContext.current
    Column(Modifier.padding(top = 8.dp)) {
        GroupedSectionHeader(title)
        when {
            result.loading -> Box(Modifier.fillMaxWidth().height(80.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
            result.error != null -> Text(
                mediaErrorMessage(context, result.error),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            result.items.isEmpty() -> Text(
                stringResource(MR.strings.no_results_found),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
            else -> LazyRow(
                contentPadding = PaddingValues(horizontal = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items(result.items.distinctBy { it.url }, key = { it.url }) { item ->
                    MediaCarouselPoster(
                        title = item.title,
                        cover = item.cover,
                        subtitle = itemSubtitle(item),
                        onClick = {
                            appNavigator.push(Route.MediaDetail(result.sourceId, item.url, item.title, item.cover))
                        },
                    )
                }
            }
        }
    }
}
