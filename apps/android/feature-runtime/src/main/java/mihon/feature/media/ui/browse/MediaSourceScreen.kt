package mihon.feature.media.ui.browse

import android.webkit.WebSettings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.network.resilience.SourceResilience
import eu.kanade.tachiyomi.ui.browse.source.browse.SourceFilterDialog
import mihon.app.di.appGraph
import mihon.feature.media.aniyomi.AniyomiSourceHost
import mihon.feature.media.aniyomi.AniyomiSourcePreferencesScreen
import mihon.feature.media.runtime.MediaHomeRow
import mihon.feature.media.runtime.MediaItem
import mihon.feature.media.ui.MediaCarouselPoster
import mihon.feature.media.ui.MediaErrorState
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaPosterCell
import mihon.feature.media.ui.extensions.MediaSourceSettingsScreen
import mihon.feature.sources.LanguageGroups
import mihon.feature.sources.browse.SourceLanguageSwitch
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.FilterList
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.Settings
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import yorin.navigation.Route

/** One media source: its home rows as carousels, and search. */
class MediaSourceScreen(private val sourceId: Long) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val viewModel = assistedMetroViewModel<MediaSourceViewModel, MediaSourceViewModel.Factory> {
            create(sourceId, null)
        }
        val state by viewModel.state.collectAsStateWithLifecycle()
        val pager by viewModel.pager.collectAsStateWithLifecycle()
        val installed by LocalContext.current.appGraph.mediaSourceManager.installed.collectAsState()
        val source = installed?.get(sourceId)
        var query by rememberSaveable { mutableStateOf("") }
        val open: (
            MediaItem,
        ) -> Unit = {
            navigator.push(
                context.appGraph.routeRegistry.resolve(Route.MediaDetail(sourceId, it.url, it.title, it.cover)),
            )
        }
        val aniyomiHost = source?.host as? AniyomiSourceHost
        LaunchedEffect(aniyomiHost) { aniyomiHost?.let(viewModel::loadFilters) }
        val filters by viewModel.filters.collectAsStateWithLifecycle()
        var showFilters by rememberSaveable { mutableStateOf(false) }
        val baseUrl = source?.host?.info?.baseUrl?.takeIf { it.startsWith("http") }
        var webViewHost by rememberSaveable { mutableStateOf<String?>(null) }

        // Back from the WebView: the cookies are in the shared jar; send its User-Agent too, and retry a failed load.
        LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
            webViewHost?.let { passed ->
                webViewHost = null
                val userAgent = runCatching { WebSettings.getDefaultUserAgent(context) }.getOrNull()
                viewModel.host?.challengePassed(passed, userAgent)
                if (state.error != null || pager?.state?.value?.error != null) viewModel.retry()
            }
        }

        Scaffold(
            topBar = {
                AppBar(
                    title = source?.entry?.name?.let { LanguageGroups.strip(it, source.entry.lang) } ?: "",
                    navigateUp = navigator::pop,
                    titleExtra = {
                        val anime = source?.entry?.type.orEmpty().let { types ->
                            types.isEmpty() || types.any { it.equals("anime", ignoreCase = true) }
                        }
                        SourceLanguageSwitch(if (anime) MediaMode.ANIME else MediaMode.MOVIES_TV, sourceId) {
                            navigator.replace(MediaSourceScreen(it))
                        }
                    },
                    actions = {
                        if (filters != null) {
                            IconButton(onClick = { showFilters = true }) {
                                Icon(MaterialSymbols.Rounded.FilterList, stringResource(MR.strings.action_filter))
                            }
                        }
                        if (baseUrl != null) {
                            IconButton(
                                onClick = {
                                    webViewHost = baseUrl.toUri().host
                                    navigator.push(
                                        context.appGraph.routeRegistry.resolve(
                                            Route.WebView(baseUrl, source?.entry?.name),
                                        ),
                                    )
                                },
                            ) {
                                Icon(MaterialSymbols.Rounded.Public, stringResource(MR.strings.action_open_in_web_view))
                            }
                        }
                        if (source?.entry?.hasSettings == true ||
                            source?.host?.description?.settings?.isNotEmpty() == true
                        ) {
                            IconButton(
                                onClick = {
                                    navigator.push(
                                        if (source?.host is AniyomiSourceHost) {
                                            AniyomiSourcePreferencesScreen(sourceId)
                                        } else {
                                            MediaSourceSettingsScreen(sourceId)
                                        },
                                    )
                                },
                            ) {
                                Icon(MaterialSymbols.Rounded.Settings, stringResource(MR.strings.action_settings))
                            }
                        }
                    },
                )
            },
        ) { padding ->
            val currentFilters = filters
            if (showFilters && currentFilters != null) {
                SourceFilterDialog(
                    onDismissRequest = { showFilters = false },
                    filters = currentFilters,
                    onReset = viewModel::resetFilters,
                    onFilter = { viewModel.applyFilters(query) },
                    onUpdate = viewModel::updateFilters,
                )
            }
            Column(Modifier.padding(padding)) {
                IosSearchField(
                    query = query,
                    onQueryChange = {
                        query = it
                        viewModel.onQueryChange(it)
                    },
                    placeholder = stringResource(MR.strings.media_search_source, source?.entry?.name.orEmpty()),
                    onSearch = { viewModel.search(it) },
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                )
                val currentPager = pager
                when {
                    currentPager != null -> PagedGrid(currentPager, viewModel, open)
                    state.loading -> LoadingScreen()
                    state.error != null -> MediaErrorState(state.error!!, viewModel.host, viewModel::retry)
                    state.rows.isEmpty() -> EmptyScreen(stringResource(MR.strings.media_source_no_home))
                    else -> HomeRows(state.rows, open) { row ->
                        row.id?.let { navigator.push(MediaRowScreen(sourceId, it, row.title)) }
                    }
                }
            }
        }
    }
}

@Composable
private fun HomeRows(rows: List<MediaHomeRow>, onOpen: (MediaItem) -> Unit, onSeeAll: (MediaHomeRow) -> Unit) {
    LazyColumn(contentPadding = PaddingValues(bottom = 24.dp)) {
        items(rows, key = { it.id ?: it.title }) { row ->
            Column(Modifier.padding(top = 8.dp)) {
                GroupedSectionHeader(
                    title = row.title,
                    trailing = if (row.id != null) {
                        { TextButton(onClick = { onSeeAll(row) }) { Text(stringResource(MR.strings.media_see_all)) } }
                    } else {
                        null
                    },
                )
                LazyRow(
                    contentPadding = PaddingValues(horizontal = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    items(row.items.distinctBy { it.url }, key = { it.url }) { item ->
                        MediaCarouselPoster(
                            title = item.title,
                            cover = item.cover,
                            subtitle = itemSubtitle(item),
                            onClick = { onOpen(item) },
                        )
                    }
                }
            }
        }
    }
}

/** "SUB 12 · DUB 10" or the year and type. */
fun itemSubtitle(item: MediaItem): String? = listOfNotNull(
    item.subCount?.let { "SUB $it" },
    item.dubCount?.let { "DUB $it" },
).ifEmpty { listOfNotNull(item.type, item.year?.toString()) }.joinToString(" · ").ifBlank { null }

@Composable
internal fun PagedGrid(pager: MediaPager, viewModel: MediaSourceViewModel, onOpen: (MediaItem) -> Unit) {
    val state by pager.state.collectAsState()
    if (state.items.isEmpty()) {
        when {
            state.loading || (state.page == 0 && state.error == null) -> LoadingScreen()
            state.error != null -> MediaErrorState(state.error!!, viewModel.host, viewModel::retry)
            else -> {
                val navigator = LocalNavigator.currentOrThrow
                val context = LocalContext.current
                val baseUrl = viewModel.host?.info?.baseUrl?.takeIf { it.startsWith("http") }
                val listState = SourceResilience.listState(if (state.page > 1) 2 else 1, 0, baseUrl != null)
                if (listState.kind == SourceResilience.ListKind.EmptyFirstPage && baseUrl != null) {
                    EmptyScreen(
                        message = stringResource(MR.strings.source_empty_check_in_webview),
                        actions = listOf(
                            EmptyScreenAction(
                                stringRes = MR.strings.action_retry,
                                icon = MaterialSymbols.Rounded.Refresh,
                                onClick = viewModel::retry,
                            ),
                            EmptyScreenAction(
                                stringRes = MR.strings.action_open_in_web_view,
                                icon = MaterialSymbols.Rounded.Public,
                                onClick = {
                                    navigator.push(
                                        context.appGraph.routeRegistry.resolve(
                                            Route.WebView(baseUrl, viewModel.host?.info?.name),
                                        ),
                                    )
                                },
                            ),
                        ),
                    )
                } else {
                    EmptyScreen(stringResource(MR.strings.no_results_found))
                }
            }
        }
        return
    }
    LazyVerticalGrid(
        columns = GridCells.Adaptive(112.dp),
        contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = 24.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        itemsIndexed(state.items, key = { _, item -> item.url }) { index, item ->
            if (index >= state.items.size - 6) {
                LaunchedEffect(state.items.size) { viewModel.loadMore() }
            }
            MediaPosterCell(
                title = item.title,
                cover = item.cover,
                subtitle = itemSubtitle(item),
                onClick = { onOpen(item) },
            )
        }
        if (state.loading || state.error != null) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) {
                    if (state.loading) {
                        CircularProgressIndicator()
                    } else {
                        TextButton(onClick = viewModel::loadMore) { Text(stringResource(MR.strings.action_retry)) }
                    }
                }
            }
        }
    }
}

/** "See all" for a home row, paged through `getHomePage`. */
class MediaRowScreen(private val sourceId: Long, private val rowId: String, private val title: String) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val viewModel = assistedMetroViewModel<MediaSourceViewModel, MediaSourceViewModel.Factory> {
            create(sourceId, rowId)
        }
        val pager by viewModel.pager.collectAsStateWithLifecycle()
        Scaffold(topBar = { AppBar(title = title, navigateUp = navigator::pop) }) { padding ->
            Box(Modifier.padding(padding)) {
                pager?.let { current ->
                    PagedGrid(current, viewModel) {
                        navigator.push(
                            context.appGraph.routeRegistry.resolve(
                                Route.MediaDetail(sourceId, it.url, it.title, it.cover),
                            ),
                        )
                    }
                }
            }
        }
    }
}
