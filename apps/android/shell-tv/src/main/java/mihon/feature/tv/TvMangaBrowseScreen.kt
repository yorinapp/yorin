package mihon.feature.tv

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.paging.LoadState
import androidx.paging.compose.collectAsLazyPagingItems
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.browse.SourceUiModel
import eu.kanade.presentation.util.Screen
import eu.kanade.presentation.util.formattedMessage
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.online.HttpSource
import eu.kanade.tachiyomi.ui.browse.extension.details.SourcePreferencesScreen
import eu.kanade.tachiyomi.ui.browse.source.SourcesViewModel
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceViewModel
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import eu.kanade.tachiyomi.util.system.LocaleHelper
import kotlinx.coroutines.launch
import mihon.feature.sources.SourcesScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.FilterList
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.Search
import mihon.icons.materialsymbols.rounded.Settings
import tachiyomi.data.source.NoResultsException
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.source.interactor.GetRemoteManga
import tachiyomi.domain.source.model.Source
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen

class TvMangaBrowseScreen(
    private val initialSourceId: Long? = null,
    private val initialQuery: String? = null,
    private val initialGenre: String? = null,
) : Screen() {
    @Composable
    override fun Content() {
        TvTheme {
            val sourcesVm = metroViewModel<SourcesViewModel>()
            val sourcesState by sourcesVm.state.collectAsStateWithLifecycle()
            var failed by rememberSaveable { mutableStateOf(false) }
            LaunchedEffect(sourcesVm) {
                sourcesVm.events.collect { event ->
                    if (event == SourcesViewModel.Event.FailedFetchingSources) failed = true
                }
            }
            val listed = remember(sourcesState.items) {
                sourcesState.items.filterIsInstance<SourceUiModel.Item>().map { it.source }
            }
            // Last used duplicates a source already listed under its language or server.
            val sources = remember(listed) { listed.filterNot { it.isUsedLast } }
            var selectedId by rememberSaveable { mutableStateOf(initialSourceId) }
            // The initial search is for the first visit to its source, not for a later return to it.
            var initial by rememberSaveable { mutableStateOf(true) }
            val wanted = selectedId ?: listed.firstOrNull { it.isUsedLast }?.id
            val active = sources.firstOrNull { it.id == wanted } ?: sources.firstOrNull()
            LaunchedEffect(active?.id) {
                if (active != null && selectedId != active.id) selectedId = active.id
            }

            if (sourcesState.isLoading && !failed) {
                Box(Modifier.fillMaxSize().background(TvBackground))
                return@TvTheme
            }
            if (active == null) {
                val navigator = LocalNavigator.currentOrThrow
                val focus = remember { FocusRequester() }
                LaunchedEffect(Unit) { focus.requestFocus() }
                Column(
                    Modifier.fillMaxSize().background(TvBackground),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(24.dp),
                ) {
                    val message = if (failed) MR.strings.media_error_generic else MR.strings.source_empty_screen
                    TvEmpty(stringResource(message))
                    TvButton(
                        label = stringResource(MR.strings.label_sources),
                        icon = MaterialSymbols.Rounded.Public,
                        onClick = { navigator.push(TvUtilityHostScreen(SourcesScreen())) },
                        modifier = Modifier.focusRequester(focus),
                        accent = TvAccents.Manga,
                    )
                }
                return@TvTheme
            }

            val searchInitial = initial && active.id == initialSourceId
            TvMangaSourceContent(
                models = sourcesState.items,
                sources = sources,
                active = active,
                onSelectSource = {
                    selectedId = it.id
                    initial = false
                },
                initialQuery = initialQuery.takeIf { searchInitial },
                initialGenre = initialGenre.takeIf { searchInitial },
            )
        }
    }
}

@Composable
internal fun TvMangaSourceContent(
    models: List<SourceUiModel>,
    sources: List<Source>,
    active: Source,
    onSelectSource: (Source) -> Unit,
    initialQuery: String?,
    initialGenre: String?,
    onSelectManga: ((Manga) -> Unit)? = null,
) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val items = rememberTvItems()
    val viewModel = key(active.id) {
        assistedMetroViewModel<BrowseSourceViewModel, BrowseSourceViewModel.Factory>(
            key = "tv-manga-browse-${active.id}",
        ) {
            create(
                sourceId = active.id,
                listingQuery = initialQuery ?: initialGenre ?: GetRemoteManga.QUERY_POPULAR,
            )
        }
    }
    val browseState by viewModel.state.collectAsStateWithLifecycle()
    val pagerFlow by viewModel.mangaPagerFlowFlow.collectAsStateWithLifecycle()
    val mangaList = pagerFlow.collectAsLazyPagingItems()
    val source = browseState.source

    val listing = browseState.listing
    val defaultFilters = remember(source) { source?.getFilterList() }
    val filtered = listing is BrowseSourceViewModel.Listing.Search &&
        defaultFilters != null && listing.filters.list != defaultFilters.list
    val query = browseState.toolbarQuery.orEmpty()
    val modeLabel = when {
        listing == BrowseSourceViewModel.Listing.Popular -> stringResource(MR.strings.popular)
        listing == BrowseSourceViewModel.Listing.Latest -> stringResource(MR.strings.latest)
        query.isNotBlank() -> "${stringResource(MR.strings.action_search)}: \"$query\""
        else -> stringResource(MR.strings.ext_filtered)
    }
    var focused by remember(active.id, listing) { mutableStateOf<TvItem?>(null) }
    var genreSearched by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(active.id, source != null) {
        if (initialGenre == null || genreSearched || source == null) return@LaunchedEffect
        genreSearched = true
        viewModel.searchGenre(initialGenre)
    }
    var choosingSource by rememberSaveable { mutableStateOf(false) }
    val refresh = mangaList.loadState.refresh
    val append = mangaList.loadState.append

    fun showListing(next: BrowseSourceViewModel.Listing) {
        viewModel.resetFilters()
        viewModel.setListing(next)
    }

    TvMangaBrowseBody(
        sourceName = active.name,
        sourceLang = active.lang,
        modeLabel = modeLabel,
        focusedItem = focused.takeIf { mangaList.itemCount > 0 },
        itemCount = mangaList.itemCount,
        itemAt = { index ->
            mangaList[index]?.let { flow ->
                val manga by flow.collectAsState()
                remember(manga, onSelectManga) { items.manga(manga, fromSource = true, onSelect = onSelectManga) }
            }
        },
        loading = refresh is LoadState.Loading,
        errorMessage = if (refresh is LoadState.Error && refresh.error !is NoResultsException) {
            with(context) { refresh.error.formattedMessage }
        } else {
            null
        },
        appending = append is LoadState.Loading,
        appendFailed = append is LoadState.Error && append.error !is NoResultsException,
        onFocus = { focused = it },
        onPopular = { showListing(BrowseSourceViewModel.Listing.Popular) },
        onLatest = if (active.supportsLatest) {
            { showListing(BrowseSourceViewModel.Listing.Latest) }
        } else {
            null
        },
        onSwitchSource = if (models.isNotEmpty()) {
            { choosingSource = true }
        } else {
            null
        },
        query = query,
        onSearch = { submitted ->
            if (submitted.isEmpty()) {
                showListing(BrowseSourceViewModel.Listing.Popular)
            } else {
                viewModel.search(query = submitted)
            }
        },
        filtered = filtered,
        onFilter = if (browseState.filters.isNotEmpty()) viewModel::openFilterSheet else null,
        onSettings = if (source is ConfigurableSource) {
            { navigator.push(TvUtilityHostScreen(SourcePreferencesScreen(active.id))) }
        } else {
            null
        },
        onRetry = mangaList::retry,
        onWebView = if (source is HttpSource) {
            {
                val screen = WebViewScreen(url = source.getHomeUrl(), initialTitle = source.name, sourceId = source.id)
                navigator.push(TvUtilityHostScreen(screen))
            }
        } else {
            null
        },
    )

    if (browseState.dialog == BrowseSourceViewModel.Dialog.Filter) {
        TvSourceFilters(
            filters = browseState.filters,
            onUpdate = viewModel::setFilters,
            onReset = viewModel::resetFilters,
            onApply = {
                viewModel.search(filters = viewModel.state.value.filters)
                viewModel.setDialog(null)
            },
            onDismissRequest = { viewModel.setDialog(null) },
        )
    }

    if (choosingSource) {
        val entries = remember(models) {
            models.filterNot {
                when (it) {
                    is SourceUiModel.Header -> it.language == SourcesViewModel.LAST_USED_KEY
                    is SourceUiModel.Item -> it.source.isUsedLast
                }
            }
        }
        val firstSource = sources.firstOrNull()
        val duplicateNames = remember(sources) {
            sources.groupingBy { it.name }.eachCount().filterValues { it > 1 }.keys
        }
        TvSidePanel(
            title = stringResource(MR.strings.browse_all_sources),
            onDismissRequest = { choosingSource = false },
        ) { first ->
            items(
                entries,
                key = { model ->
                    when (model) {
                        is SourceUiModel.Header -> "header:${model.language}"
                        is SourceUiModel.Item -> model.source.key()
                    }
                },
            ) { model ->
                when (model) {
                    is SourceUiModel.Header -> Text(
                        text = model.server?.let { "Suwayomi · $it" }
                            ?: LocaleHelper.getSourceDisplayName(model.language, context),
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = 12.dp, top = 14.dp, bottom = 2.dp),
                    )
                    is SourceUiModel.Item -> {
                        val entry = model.source
                        val current = entry.id == active.id
                        TvPanelRow(
                            label = entry.name,
                            supporting = entry.lang.uppercase().takeIf { entry.name in duplicateNames },
                            selected = current,
                            onClick = {
                                choosingSource = false
                                if (!current) onSelectSource(entry)
                            },
                            modifier = if (entry == firstSource) Modifier.focusRequester(first) else Modifier,
                            trailing = if (current) MaterialSymbols.Rounded.Check else null,
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun TvMangaBrowseBody(
    sourceName: String,
    sourceLang: String,
    modeLabel: String,
    focusedItem: TvItem?,
    items: List<TvItem> = emptyList(),
    loading: Boolean = false,
    errorMessage: String? = null,
    query: String = "",
    filtered: Boolean = false,
    appending: Boolean = false,
    appendFailed: Boolean = false,
    onFocus: (TvItem) -> Unit = {},
    onPopular: () -> Unit = {},
    onLatest: (() -> Unit)? = null,
    onSwitchSource: (() -> Unit)? = null,
    onSearch: (String) -> Unit = {},
    onFilter: (() -> Unit)? = null,
    onSettings: (() -> Unit)? = null,
    onRetry: () -> Unit = {},
    onWebView: (() -> Unit)? = null,
    itemCount: Int = items.size,
    itemAt: (@Composable (Int) -> TvItem?)? = null,
) {
    val start = LocalTvContentStart.current
    val listState = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val actionsFocus = remember { FocusRequester() }
    val cardFocus = remember { FocusRequester() }
    var lastCard by rememberSaveable { mutableStateOf<String?>(null) }
    val restoreKey = remember { lastCard ?: focusedItem?.key }
    var searching by rememberSaveable(sourceName, sourceLang) { mutableStateOf(false) }
    var entered by rememberSaveable { mutableStateOf(false) }
    var moved by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        if (restoreKey == null && !searching && (entered || itemCount == 0)) {
            withFrameNanos {}
            actionsFocus.requestFocus()
        }
    }

    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .background(TvBackground)
            .onPreviewKeyEvent {
                if (it.type == KeyEventType.KeyDown) moved = true
                false
            }
            .tvKeepFocus(cardFocus, actionsFocus),
    ) {
        val columns = tvPosterColumns(maxWidth, start)
        TvBackdrop(focusedItem)
        TvFocusPadding(36.dp) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize().focusGroup(),
                contentPadding = PaddingValues(
                    top = YorinFocusTokens.SafeVertical,
                    bottom = YorinFocusTokens.SafeVertical + 20.dp,
                ),
            ) {
                item(key = "spotlight") {
                    Column(
                        Modifier.padding(start = start).widthIn(max = TvDimens.TitleTextWidth),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Text(
                            text = listOf(sourceName, sourceLang).filter { it.isNotBlank() }
                                .joinToString("  ·  ") { it.uppercase() },
                            style = TvEyebrow,
                            color = TvAccents.Manga,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = focusedItem?.title ?: sourceName,
                            style = MaterialTheme.typography.displaySmall,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = listOfNotNull(modeLabel, focusedItem?.meta?.takeIf { it.isNotBlank() })
                                .joinToString("  ·  "),
                            style = MaterialTheme.typography.bodyLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                item(key = "actions") {
                    val active = TvAccents.Manga.copy(alpha = 0.32f)
                    LazyRow(
                        modifier = Modifier
                            .focusRequester(actionsFocus)
                            .onFocusChanged {
                                if (it.hasFocus) {
                                    lastCard = null
                                    scope.launch { listState.animateScrollToItem(0) }
                                }
                            }
                            .tvRow()
                            .focusRestorer(),
                        contentPadding = PaddingValues(
                            start = start,
                            end = YorinFocusTokens.SafeHorizontal,
                            top = 20.dp,
                            bottom = 22.dp,
                        ),
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        item(key = "popular") {
                            val popular = stringResource(MR.strings.popular)
                            TvButton(popular, null, onPopular, accent = active.takeIf { modeLabel == popular })
                        }
                        if (onLatest != null) {
                            item(key = "latest") {
                                val latest = stringResource(MR.strings.latest)
                                TvButton(latest, null, onLatest, accent = active.takeIf { modeLabel == latest })
                            }
                        }
                        if (onSwitchSource != null) {
                            item(key = "switch") {
                                TvButton(
                                    label = stringResource(MR.strings.media_download_change_source),
                                    icon = null,
                                    onClick = onSwitchSource,
                                    trailingIcon = MaterialSymbols.Rounded.KeyboardArrowDown,
                                )
                            }
                        }
                        item(key = "search") {
                            TvButton(
                                label = stringResource(MR.strings.action_search),
                                icon = MaterialSymbols.Rounded.Search,
                                onClick = { searching = !searching },
                                accent = active.takeIf { query.isNotBlank() || searching },
                            )
                        }
                        if (onFilter != null) {
                            item(key = "filter") {
                                TvButton(
                                    label = stringResource(MR.strings.action_filter),
                                    icon = MaterialSymbols.Rounded.FilterList,
                                    onClick = onFilter,
                                    accent = active.takeIf { filtered },
                                )
                            }
                        }
                        if (onSettings != null) {
                            item(key = "settings") {
                                TvButton(
                                    label = stringResource(MR.strings.action_settings),
                                    icon = MaterialSymbols.Rounded.Settings,
                                    onClick = onSettings,
                                )
                            }
                        }
                    }
                }
                if (searching) {
                    item(key = "search-field") {
                        var draft by rememberSaveable(query) { mutableStateOf(query) }
                        BackHandler {
                            searching = false
                            actionsFocus.requestFocus()
                        }
                        TvSearchField(
                            query = draft,
                            onQuery = { draft = it },
                            onSubmit = {
                                searching = false
                                onSearch(it.trim())
                            },
                            hint = stringResource(MR.strings.action_search_hint),
                        )
                    }
                }
                if (itemCount == 0 && loading) {
                    items(2, key = { "placeholder-$it" }) { row ->
                        TvPosterRow(first = row == 0) {
                            repeat(columns) { TvPlaceholderCard(TvDimens.PosterWidth, wide = false) }
                        }
                    }
                } else if (itemCount == 0 && errorMessage != null) {
                    item(key = "error") {
                        BrowseError(errorMessage, onRetry, onWebView)
                    }
                } else if (itemCount == 0) {
                    item(key = "empty") {
                        TvEmpty(
                            message = stringResource(MR.strings.no_results_found),
                            modifier = Modifier.padding(top = TvDimens.EmptyTopInline),
                        )
                    }
                } else {
                    items((itemCount + columns - 1) / columns, key = { "row-$it" }) { row ->
                        TvPosterRow(first = row == 0) {
                            for (index in row * columns until minOf(itemCount, (row + 1) * columns)) {
                                key(index) {
                                    val item = if (itemAt != null) itemAt(index) else items.getOrNull(index)
                                    if (item != null) {
                                        val target = if (restoreKey == null) index == 0 else item.key == restoreKey
                                        if (target && !moved && (!entered || restoreKey != null)) {
                                            LaunchedEffect(Unit) {
                                                withFrameNanos {}
                                                if (!moved) entered = cardFocus.requestFocus()
                                            }
                                        }
                                        TvCard(
                                            item = item,
                                            width = TvDimens.PosterWidth,
                                            wide = false,
                                            onFocus = {
                                                searching = false
                                                lastCard = item.key
                                                onFocus(item)
                                            },
                                            modifier = if (target) Modifier.focusRequester(cardFocus) else Modifier,
                                        )
                                    }
                                }
                            }
                        }
                    }
                    if (appending) {
                        item(key = "append-placeholder") {
                            TvPosterRow(first = false) {
                                repeat(columns) { TvPlaceholderCard(TvDimens.PosterWidth, wide = false) }
                            }
                        }
                    } else if (appendFailed) {
                        item(key = "append-error") {
                            Box(
                                Modifier.fillMaxWidth().padding(vertical = 24.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                TvButton(
                                    label = stringResource(MR.strings.action_retry),
                                    icon = MaterialSymbols.Rounded.Refresh,
                                    onClick = onRetry,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

// Focus scrolling measures unscaled bounds, not the ring and glow extending beyond them.
@Composable
internal fun TvFocusPadding(padding: Dp, content: @Composable () -> Unit) {
    val inset = with(LocalDensity.current) { padding.toPx() }
    val spec = remember(inset) {
        object : BringIntoViewSpec {
            override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float {
                val room = (containerSize - size).coerceAtLeast(0f)
                val edge = minOf(inset, room / 2)
                return offset - offset.coerceIn(edge, room - edge)
            }
        }
    }
    CompositionLocalProvider(LocalBringIntoViewSpec provides spec, content = content)
}

@Composable
private fun BrowseError(message: String, onRetry: () -> Unit, onWebView: (() -> Unit)?) {
    Column(
        Modifier.fillMaxWidth().padding(
            start = LocalTvContentStart.current,
            end = YorinFocusTokens.SafeHorizontal,
            top = TvDimens.EmptyTopInline,
        ),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Text(
            text = message,
            style = MaterialTheme.typography.titleMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            TvButton(
                label = stringResource(MR.strings.action_retry),
                icon = MaterialSymbols.Rounded.Refresh,
                onClick = onRetry,
                accent = TvAccents.Manga,
            )
            if (onWebView != null) {
                TvButton(
                    label = stringResource(MR.strings.action_open_in_web_view),
                    icon = MaterialSymbols.Rounded.Public,
                    onClick = onWebView,
                )
            }
        }
    }
}
