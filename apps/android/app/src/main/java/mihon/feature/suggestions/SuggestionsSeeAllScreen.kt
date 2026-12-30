package mihon.feature.suggestions

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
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
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvInitialFocus

/** See all: the full page of the row it was tapped from, with the other row one tab away. */
class SuggestionsSeeAllScreen(private val target: SuggestionsTarget, private val start: Tab) : Screen() {

    enum class Tab { RECOMMENDED, SOURCE }

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = rememberSuggestionsHost(target)
        val info by viewModel.info.collectAsStateWithLifecycle()
        val source by viewModel.source.collectAsStateWithLifecycle()
        val recommended by viewModel.recommended.collectAsStateWithLifecycle()
        val library by viewModel.library.collectAsStateWithLifecycle()
        val lastAction by viewModel.lastAction.collectAsState()
        val english by viewModel.englishTitles.collectAsState()
        val working by viewModel.working.collectAsStateWithLifecycle()
        var tab by rememberSaveable { mutableStateOf(start) }
        var sheet by remember { mutableStateOf<RecommendedCard?>(null) }

        SuggestionsEvents(viewModel)
        // Both rows come from the cache after the page's own load; a failed one is asked again here.
        LaunchedEffect(Unit) { viewModel.loadVisible() }

        val sourceName = info?.sourceName.orEmpty()
        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.suggestions),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { padding ->
            SuggestionsSeeAllContent(
                tab = tab,
                onTab = { tab = it },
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
                    onRetrySource = viewModel::retrySource,
                    onRetryRecommended = viewModel::retryRecommended,
                    onOpenSource = viewModel::open,
                    onAddSource = viewModel::addToLibrary.takeIf { viewModel.canAdd },
                    onSearchSource = { viewModel.searchAll(it) },
                    onOpenRecommended = { sheet = it },
                ),
            )
        }

        sheet?.let { card ->
            RecommendationSheetFor(viewModel, card, sourceName, lastAction, english, working) { sheet = null }
        }
    }
}

/** See all's grid for the given states; the screen and the debug preview share it. */
@Composable
fun SuggestionsSeeAllContent(
    tab: SuggestionsSeeAllScreen.Tab,
    onTab: (SuggestionsSeeAllScreen.Tab) -> Unit,
    padding: PaddingValues,
    sourceName: String,
    sourceId: Long,
    source: RowState<SourceCard>,
    recommended: RowState<RecommendedCard>,
    library: LibraryMarks,
    english: Boolean,
    actions: SuggestionsActions,
) {
    LazyVerticalGrid(
        columns = GridCells.Adaptive(100.dp),
        modifier = Modifier.fillMaxSize().then(tvInitialFocus()),
        contentPadding = PaddingValues(
            start = 16.dp,
            end = 16.dp,
            top = padding.calculateTopPadding() + 4.dp,
            bottom = padding.calculateBottomPadding() + 24.dp,
        ),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item(span = { GridItemSpan(maxLineSpan) }) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                FilterPill(
                    selected = tab == SuggestionsSeeAllScreen.Tab.RECOMMENDED,
                    onClick = { onTab(SuggestionsSeeAllScreen.Tab.RECOMMENDED) },
                    label = { Text(stringResource(MR.strings.suggestions_recommended)) },
                )
                FilterPill(
                    selected = tab == SuggestionsSeeAllScreen.Tab.SOURCE,
                    onClick = { onTab(SuggestionsSeeAllScreen.Tab.SOURCE) },
                    label = { Text(stringResource(MR.strings.suggestions_from_source, sourceName)) },
                )
            }
        }
        when (tab) {
            SuggestionsSeeAllScreen.Tab.SOURCE -> sourceTab(source, library, sourceId, sourceName, actions)
            SuggestionsSeeAllScreen.Tab.RECOMMENDED -> recommendedTab(recommended, library, english, actions)
        }
    }
}

private fun LazyGridScope.fullWidth(content: @Composable () -> Unit) =
    item(span = { GridItemSpan(maxLineSpan) }) { content() }

private fun LazyGridScope.sourceTab(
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

private fun LazyGridScope.recommendedTab(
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
