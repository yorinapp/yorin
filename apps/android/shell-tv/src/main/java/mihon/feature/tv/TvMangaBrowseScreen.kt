package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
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
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import tachiyomi.data.source.NoResultsException
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.source.interactor.GetRemoteManga
import tachiyomi.domain.source.model.Pin
import tachiyomi.domain.source.model.Source
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen

/**
 * The manga sources on TV: one chip per source, then its popular, latest, searched or filtered titles as a poster
 * grid. Opens on [initialSourceId] when given, searching it for [initialQuery] or, as the phone's tag search, for
 * the [initialGenre] filter (its name when the source has no such filter).
 */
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
            val listed = remember(sourcesState.items) {
                sourcesState.items.filterIsInstance<SourceUiModel.Item>().map { it.source }
            }
            // The last used source is listed twice, first and under its language: the chips keep the steady order,
            // or the source just picked (now the last used) would jump to the front.
            val sources = remember(listed) { listed.filterNot { it.isUsedLast } }
            var selectedId by rememberSaveable { mutableStateOf(initialSourceId) }
            // The initial search is for the first visit to its source, not for a later return to it.
            var initial by rememberSaveable { mutableStateOf(true) }
            val wanted = selectedId ?: listed.firstOrNull { it.isUsedLast }?.id
            val active = sources.firstOrNull { it.id == wanted } ?: sources.firstOrNull()
            LaunchedEffect(active?.id) {
                if (active != null && selectedId != active.id) selectedId = active.id
            }

            // The built-in Local source is always listed: once loaded, there is a source.
            if (sourcesState.isLoading || active == null) {
                Box(Modifier.fillMaxSize().background(TvBackground))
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

    var focused by remember { mutableStateOf<TvItem?>(null) }
    var lastCard by rememberSaveable(active.id) { mutableStateOf<String?>(null) }
    // Every move writes it, so it's read unobserved: observed, each press would recompose every row of posters.
    val restoreKey = Snapshot.withoutReadObservation { lastCard }
    var query by rememberSaveable(active.id) { mutableStateOf(browseState.toolbarQuery.orEmpty()) }
    // The field shows what was searched, also when the search came from outside (an initial query, a genre).
    LaunchedEffect(browseState.toolbarQuery) { query = browseState.toolbarQuery.orEmpty() }
    var genreSearched by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(source != null) {
        if (initialGenre == null || genreSearched || source == null) return@LaunchedEffect
        genreSearched = true
        viewModel.searchGenre(initialGenre)
    }
    var choosingSource by rememberSaveable { mutableStateOf(false) }
    // Focus moves into the posters once, when the screen opens and the remote hasn't moved yet: never on a source or
    // listing switch, where the user is still on the chips.
    var focusedOnce by rememberSaveable { mutableStateOf(false) }
    var moved by remember { mutableStateOf(false) }

    val duplicateNames = remember(sources) {
        sources.groupingBy { it.name }.eachCount().filterValues { it > 1 }.keys
    }
    fun sourceLabel(entry: Source) =
        if (entry.name in duplicateNames) "${entry.name} (${entry.lang.uppercase()})" else entry.name
    // The null chip opens the panel of every source.
    val longRow = sources.size > SOURCE_ROW_MAX
    val sourceOptions = buildList<Pair<Long?, String>> {
        if (longRow) add(null to stringResource(MR.strings.media_choose_source))
        sources
            .filter { !longRow || Pin.Actual in it.pin || it.id == active.id }
            .forEach { add(it.id to sourceLabel(it)) }
    }

    val sourceRowFocus = remember { FocusRequester() }
    val firstCardFocus = remember { FocusRequester() }
    val restoreFocus = remember { FocusRequester() }
    val listState = rememberLazyListState()
    val sourceRowState = rememberLazyListState(sourceOptions.indexOfFirst { it.first == active.id }.coerceAtLeast(0))
    val scope = rememberCoroutineScope()

    val refresh = mangaList.loadState.refresh
    val append = mangaList.loadState.append
    val count = mangaList.itemCount

    LaunchedEffect(Unit) {
        if (focusedOnce) return@LaunchedEffect
        withFrameNanos {}
        runCatching { sourceRowFocus.requestFocus() }
    }
    LaunchedEffect(active.id, count > 0) {
        if (count == 0) return@LaunchedEffect
        withFrameNanos {}
        when {
            lastCard != null -> runCatching { restoreFocus.requestFocus() }
            !focusedOnce && !moved -> runCatching { firstCardFocus.requestFocus() }
        }
        focusedOnce = true
    }

    val listing = browseState.listing
    val defaultFilters = remember(source) { source?.getFilterList() }
    val start = LocalTvContentStart.current

    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .background(TvBackground)
            .onPreviewKeyEvent {
                if (it.type == KeyEventType.KeyDown) moved = true
                false
            }
            .tvKeepFocus(restoreFocus, firstCardFocus, sourceRowFocus),
    ) {
        val columns = tvPosterColumns(maxWidth, start)
        TvBackdrop(focused)
        // A column of rows as in the TV library rather than a grid: the chip rows run edge to edge like every TV chip
        // row, so the first and last chips grow and glow unclipped.
        LazyColumn(
            state = listState,
            modifier = Modifier
                .fillMaxSize()
                .focusGroup(),
            contentPadding = PaddingValues(top = YorinFocusTokens.SafeVertical, bottom = YorinFocusTokens.SafeVertical),
        ) {
            item(key = "title") {
                Text(
                    text = stringResource(MR.strings.tvui_browse_sources),
                    style = MaterialTheme.typography.headlineSmall,
                    modifier = Modifier.padding(start = start, bottom = 6.dp),
                )
            }
            item(key = "sources") {
                Box(Modifier.onFocusChanged { if (it.hasFocus) scope.launch { listState.animateScrollToItem(0) } }) {
                    TvChips(
                        options = sourceOptions,
                        selected = active.id,
                        onSelect = { id ->
                            if (id == null) {
                                choosingSource = true
                            } else if (id != active.id) {
                                focused = null
                                sources.firstOrNull { it.id == id }?.let(onSelectSource)
                            }
                        },
                        selectedFocus = sourceRowFocus,
                        state = sourceRowState,
                    )
                }
            }
            item(key = "listing") {
                val filtered = listing is BrowseSourceViewModel.Listing.Search &&
                    defaultFilters != null &&
                    listing.filters.list != defaultFilters.list
                TvChips(
                    options = listOfNotNull(
                        BrowseChip.Popular to stringResource(MR.strings.popular),
                        (BrowseChip.Latest to stringResource(MR.strings.latest)).takeIf { active.supportsLatest },
                        (BrowseChip.Filter to stringResource(MR.strings.action_filter))
                            .takeIf { browseState.filters.isNotEmpty() },
                        (BrowseChip.Settings to stringResource(MR.strings.action_settings))
                            .takeIf { source is ConfigurableSource },
                    ),
                    selected = when {
                        listing == BrowseSourceViewModel.Listing.Popular -> BrowseChip.Popular
                        listing == BrowseSourceViewModel.Listing.Latest -> BrowseChip.Latest
                        filtered -> BrowseChip.Filter
                        else -> null
                    },
                    onSelect = { chip ->
                        when (chip) {
                            BrowseChip.Popular, BrowseChip.Latest -> {
                                query = ""
                                lastCard = null
                                viewModel.resetFilters()
                                viewModel.setListing(
                                    if (chip == BrowseChip.Popular) {
                                        BrowseSourceViewModel.Listing.Popular
                                    } else {
                                        BrowseSourceViewModel.Listing.Latest
                                    },
                                )
                            }
                            BrowseChip.Filter -> viewModel.openFilterSheet()
                            BrowseChip.Settings -> navigator.push(
                                TvUtilityHostScreen(SourcePreferencesScreen(active.id)),
                            )
                            null -> Unit
                        }
                    },
                )
            }
            item(key = "search") {
                Box(Modifier.padding(top = 10.dp)) {
                    TvSearchField(
                        query = query,
                        onQuery = { query = it },
                        onSubmit = { submitted ->
                            val trimmed = submitted.trim()
                            lastCard = null
                            if (trimmed.isEmpty()) {
                                viewModel.setListing(BrowseSourceViewModel.Listing.Popular)
                            } else {
                                viewModel.search(query = trimmed)
                            }
                        },
                        hint = stringResource(MR.strings.action_search_hint),
                        focusOnOpen = false,
                    )
                }
            }

            if (count == 0 && refresh is LoadState.Loading) {
                items(2, key = { "placeholder-$it" }) { row ->
                    TvPosterRow(first = row == 0) {
                        repeat(columns) { TvPlaceholderCard(TvDimens.PosterWidth, wide = false) }
                    }
                }
            } else if (count == 0 && refresh is LoadState.Error && refresh.error !is NoResultsException) {
                item(key = "error") {
                    Column(
                        Modifier
                            .fillMaxWidth()
                            .padding(
                                start = start,
                                end = YorinFocusTokens.SafeHorizontal,
                                top = TvDimens.EmptyTopInline,
                            ),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        Text(
                            text = with(context) { refresh.error.formattedMessage },
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            textAlign = TextAlign.Center,
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                            TvButton(
                                label = stringResource(MR.strings.action_retry),
                                icon = MaterialSymbols.Rounded.Refresh,
                                onClick = mangaList::retry,
                                accent = TvAccents.Manga,
                            )
                            // Where a Cloudflare check or a login usually unblocks the source, as on the phone.
                            if (source is HttpSource) {
                                TvButton(
                                    label = stringResource(MR.strings.action_open_in_web_view),
                                    icon = MaterialSymbols.Rounded.Public,
                                    onClick = {
                                        val screen = WebViewScreen(
                                            url = source.getHomeUrl(),
                                            initialTitle = source.name,
                                            sourceId = source.id,
                                        )
                                        navigator.push(TvUtilityHostScreen(screen))
                                    },
                                )
                            }
                        }
                    }
                }
            } else if (count == 0) {
                item(key = "empty") {
                    TvEmpty(
                        message = stringResource(MR.strings.no_results_found),
                        modifier = Modifier.padding(top = TvDimens.EmptyTopInline),
                    )
                }
            } else {
                items((count + columns - 1) / columns, key = { "row-$it" }) { row ->
                    TvPosterRow(first = row == 0) {
                        for (index in row * columns until minOf(count, (row + 1) * columns)) {
                            val mangaFlow = mangaList[index]
                            if (mangaFlow != null) {
                                key(index) {
                                    val manga by mangaFlow.collectAsState()
                                    val tvItem = remember(manga, onSelectManga) {
                                        items.manga(manga, fromSource = true, onSelect = onSelectManga)
                                    }
                                    TvCard(
                                        item = tvItem,
                                        width = TvDimens.PosterWidth,
                                        wide = false,
                                        onFocus = {
                                            focused = tvItem
                                            lastCard = tvItem.key
                                        },
                                        modifier = when {
                                            tvItem.key == restoreKey -> Modifier.focusRequester(restoreFocus)
                                            index == 0 -> Modifier.focusRequester(firstCardFocus)
                                            else -> Modifier
                                        },
                                    )
                                }
                            }
                        }
                    }
                }

                if (append is LoadState.Loading) {
                    item(key = "append-placeholder") {
                        TvPosterRow(first = false) {
                            repeat(columns) { TvPlaceholderCard(TvDimens.PosterWidth, wide = false) }
                        }
                    }
                } else if (append is LoadState.Error && append.error !is NoResultsException) {
                    item(key = "append-error") {
                        Box(
                            Modifier.fillMaxWidth().padding(vertical = 16.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            TvButton(
                                label = stringResource(MR.strings.action_retry),
                                icon = MaterialSymbols.Rounded.Refresh,
                                onClick = mangaList::retry,
                            )
                        }
                    }
                }
            }
        }
    }

    if (browseState.dialog == BrowseSourceViewModel.Dialog.Filter) {
        TvSourceFilters(
            filters = browseState.filters,
            onUpdate = viewModel::setFilters,
            onReset = viewModel::resetFilters,
            onApply = {
                lastCard = null
                viewModel.search(filters = viewModel.state.value.filters)
                viewModel.setDialog(null)
            },
            onDismissRequest = { viewModel.setDialog(null) },
        )
    }

    if (choosingSource) {
        TvSidePanel(
            title = stringResource(MR.strings.browse_all_sources),
            onDismissRequest = { choosingSource = false },
        ) { first ->
            items(
                models,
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
                        val current = model.source.id == active.id
                        TvPanelRow(
                            label = sourceLabel(model.source),
                            selected = current,
                            onClick = {
                                choosingSource = false
                                if (!current) {
                                    focused = null
                                    onSelectSource(model.source)
                                }
                            },
                            // Its own entry, not its Last used copy at the top.
                            modifier = if (current && !model.source.isUsedLast) {
                                Modifier.focusRequester(first)
                            } else {
                                Modifier
                            },
                            trailing = if (current) MaterialSymbols.Rounded.Check else null,
                        )
                    }
                }
            }
        }
    }
}

private enum class BrowseChip { Popular, Latest, Filter, Settings }

/** Past this many sources, the source row keeps only the pinned and current ones. */
private const val SOURCE_ROW_MAX = 8
