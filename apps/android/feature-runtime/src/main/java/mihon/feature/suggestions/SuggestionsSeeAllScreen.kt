package mihon.feature.suggestions

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvFocusOnEnter

/**
 * The full list of one row, from its See all and from the series menu: Suggestions is From <source>,
 * Recommendations is Recommended.
 */
class SuggestionsSeeAllScreen(private val target: SuggestionsTarget, private val page: Page) : Screen() {

    enum class Page(val menuId: String) { SOURCE("suggestions"), RECOMMENDED("recommendations") }

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = rememberSuggestionsHost(target)
        val info by viewModel.info.collectAsStateWithLifecycle()
        val source by viewModel.fullSource.collectAsStateWithLifecycle()
        val recommended by viewModel.recommended.collectAsStateWithLifecycle()
        val library by viewModel.library.collectAsStateWithLifecycle()
        val lastAction by viewModel.lastAction.collectAsState()
        val english by viewModel.englishTitles.collectAsState()
        val working by viewModel.working.collectAsStateWithLifecycle()
        var sheet by remember { mutableStateOf<RecommendedCard?>(null) }

        SuggestionsEvents(viewModel)
        LaunchedEffect(Unit) {
            when (page) {
                Page.SOURCE -> viewModel.loadFullSource()
                Page.RECOMMENDED -> viewModel.loadRecommendations()
            }
        }

        val sourceName = info?.sourceName.orEmpty()
        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(page.title),
                    subtitle = info?.takeIf { page == Page.SOURCE }
                        ?.let { stringResource(MR.strings.suggestions_from_source, it.sourceName) },
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { padding ->
            SuggestionsSeeAllContent(
                page = page,
                padding = padding,
                sourceName = sourceName,
                sourceId = info?.sourceId ?: 0L,
                source = source,
                recommended = recommended,
                library = library,
                english = english,
                actions = SuggestionsActions(
                    onToggle = {},
                    onSeeAllSource = {},
                    onSeeAllRecommended = {},
                    onRetrySource = viewModel::retryFullSource,
                    onRetryRecommended = viewModel::retryRecommended,
                    onOpenSource = viewModel::open,
                    onAddSource = viewModel::addToLibrary.takeIf { viewModel.canAdd },
                    onSearchSource = { viewModel.searchAll(it) },
                    onOpenRecommended = { sheet = it },
                ),
                onLoadMore = viewModel::loadMoreSource,
            )
        }

        sheet?.let { card ->
            RecommendationSheetFor(viewModel, card, sourceName, lastAction, english, working) { sheet = null }
        }
    }
}

/** How many cards from the end the next pages are asked for. */
private const val LOAD_MORE_MARGIN = 12

/** A full list's grid for the given states; the screen and the debug preview share it. */
@Composable
fun SuggestionsSeeAllContent(
    page: SuggestionsSeeAllScreen.Page,
    padding: PaddingValues,
    sourceName: String,
    sourceId: Long,
    source: SourceFullState,
    recommended: RowState<RecommendedCard>,
    library: LibraryMarks,
    english: Boolean,
    actions: SuggestionsActions,
    onLoadMore: () -> Unit = {},
) {
    val gridState = rememberLazyGridState()
    val nearEnd by remember {
        derivedStateOf {
            val layout = gridState.layoutInfo
            (layout.visibleItemsInfo.lastOrNull()?.index ?: 0) >= layout.totalItemsCount - LOAD_MORE_MARGIN
        }
    }
    LaunchedEffect(nearEnd, source.round, source.hasMore) {
        if (page == SuggestionsSeeAllScreen.Page.SOURCE && nearEnd && source.hasMore) onLoadMore()
    }
    val row = if (page == SuggestionsSeeAllScreen.Page.SOURCE) source.row else recommended
    val answered = row != RowState.Idle && row != RowState.Loading

    LazyVerticalGrid(
        columns = GridCells.Adaptive(100.dp),
        state = gridState,
        // On TV the focus waits for the answer: the skeletons have nothing to take it.
        modifier = Modifier.fillMaxSize().then(if (answered) Modifier.tvFocusOnEnter() else Modifier),
        contentPadding = PaddingValues(
            start = 16.dp,
            end = 16.dp,
            top = padding.calculateTopPadding() + 4.dp,
            bottom = padding.calculateBottomPadding() + 24.dp,
        ),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        when (page) {
            SuggestionsSeeAllScreen.Page.SOURCE -> {
                sourcePage(source.row, library, sourceId, sourceName, actions)
                if (source.loadingMore) fullWidth { SuggestionSkeletonRow() }
            }
            SuggestionsSeeAllScreen.Page.RECOMMENDED -> recommendedPage(recommended, library, english, actions)
        }
    }
}

private fun LazyGridScope.fullWidth(content: @Composable () -> Unit) =
    item(span = { GridItemSpan(maxLineSpan) }) { content() }

private fun LazyGridScope.sourcePage(
    state: RowState<SourceCard>,
    library: LibraryMarks,
    sourceId: Long,
    sourceName: String,
    actions: SuggestionsActions,
) {
    when (state) {
        RowState.Idle, RowState.Loading -> fullWidth { SuggestionSkeletonRow() }
        RowState.Empty -> fullWidth { SuggestionNote(stringResource(MR.strings.suggestions_empty_source, sourceName)) }
        RowState.Failed -> fullWidth {
            SuggestionNote(stringResource(MR.strings.suggestions_failed_source, sourceName), actions.onRetrySource)
        }
        is RowState.Loaded -> items(state.items, key = { "s:" + it.url }) { card ->
            SourceSuggestionCard(
                card = card,
                inLibrary = library.source(sourceId, card),
                onOpen = actions.onOpenSource,
                onAdd = actions.onAddSource,
                onSearchAll = actions.onSearchSource,
                width = 100.dp,
            )
        }
    }
}

private fun LazyGridScope.recommendedPage(
    state: RowState<RecommendedCard>,
    library: LibraryMarks,
    english: Boolean,
    actions: SuggestionsActions,
) {
    when (state) {
        RowState.Idle, RowState.Loading -> fullWidth { SuggestionSkeletonRow() }
        RowState.Empty -> fullWidth { SuggestionNote(stringResource(MR.strings.suggestions_empty_recommended)) }
        RowState.Failed -> fullWidth {
            SuggestionNote(stringResource(MR.strings.suggestions_failed_recommended), actions.onRetryRecommended)
        }
        is RowState.Loaded -> {
            val best = state.items.filter { it.providers.size > 1 }
            if (best.isNotEmpty()) {
                group(
                    key = "best",
                    title = { stringResource(MR.strings.suggestions_best_matches) },
                    subtitle = { stringResource(MR.strings.suggestions_best_matches_subtitle) },
                    cards = best,
                    library = library,
                    english = english,
                    onOpen = actions.onOpenRecommended,
                )
            }
            Suggestions.Provider.entries.forEach { provider ->
                val cards = state.items.filter { provider.key in it.providers }
                if (cards.isNotEmpty()) {
                    group(
                        key = provider.key,
                        title = { providerName(provider) },
                        subtitle = {
                            stringResource(
                                when (provider) {
                                    Suggestions.Provider.ANILIST -> MR.strings.suggestions_by_rating
                                    Suggestions.Provider.MANGAUPDATES -> MR.strings.suggestions_mangaupdates_subtitle
                                    Suggestions.Provider.MYANIMELIST -> MR.strings.suggestions_myanimelist_subtitle
                                },
                            )
                        },
                        cards = cards,
                        library = library,
                        english = english,
                        onOpen = actions.onOpenRecommended,
                    )
                }
            }
            if (state.failed.isNotEmpty()) {
                fullWidth { SuggestionNote(providerFailureText(state.failed), actions.onRetryRecommended) }
            }
        }
    }
}

private fun LazyGridScope.group(
    key: String,
    title: @Composable () -> String,
    subtitle: @Composable () -> String,
    cards: List<RecommendedCard>,
    library: LibraryMarks,
    english: Boolean,
    onOpen: (RecommendedCard) -> Unit,
) {
    fullWidth {
        androidx.compose.foundation.layout.Column(Modifier.padding(top = 10.dp)) {
            Text(
                title(),
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onBackground,
            )
            Text(subtitle(), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
    items(cards, key = { key + ":" + it.title + it.ids }) { card ->
        val labels = Suggestions.Provider.entries.associateWith { providerMark(it) }
        SuggestionCard(
            title = card.displayTitle(english),
            cover = card.cover,
            marks = card.providerList.joinToString(" · ") { labels.getValue(it) },
            inLibrary = library.recommended(card),
            onClick = { onOpen(card) },
            width = 100.dp,
        )
    }
}
