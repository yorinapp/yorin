package mihon.feature.suggestions

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceScreen
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen
import eu.kanade.tachiyomi.ui.manga.MangaScreen
import eu.kanade.tachiyomi.util.system.toast
import mihon.app.di.appGraph
import mihon.feature.media.ui.browse.MediaSourceScreen
import mihon.feature.media.ui.detail.MediaDetailScreen
import mihon.feature.titlepage.TitleMenuEntry
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.roundedfilled.Star
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import java.io.Serializable

/** The page a Suggestions section belongs to: a manga, or an anime on a media source. */
sealed interface SuggestionsTarget : Serializable {
    data class Manga(val mangaId: Long) : SuggestionsTarget
    data class Anime(val sourceId: Long, val url: String, val series: SuggestionsSeries) : SuggestionsTarget
}

@Composable
fun rememberSuggestionsHost(target: SuggestionsTarget): SuggestionsHost = when (target) {
    is SuggestionsTarget.Manga ->
        assistedMetroViewModel<SuggestionsViewModel, SuggestionsViewModel.Factory> { create(target.mangaId) }
    is SuggestionsTarget.Anime ->
        assistedMetroViewModel<AnimeSuggestionsViewModel, AnimeSuggestionsViewModel.Factory> {
            create(target.sourceId, target.url)
        }.also { it.provide(target.series) }
}

/** The full pages the series menu offers: one per row that is on, none with Suggestions off. */
@Composable
fun suggestionsMenuPages(): List<SuggestionsSeeAllScreen.Page> {
    val context = LocalContext.current
    val preferences = remember { context.appGraph.libraryPreferences }
    val enabled by preferences.suggestionsEnabled.collectAsState()
    val fromOn by preferences.suggestionsFromSource.collectAsState()
    val recommendedOn by preferences.suggestionsRecommended.collectAsState()
    if (!enabled) return emptyList()
    return listOfNotNull(
        SuggestionsSeeAllScreen.Page.SOURCE.takeIf { fromOn },
        SuggestionsSeeAllScreen.Page.RECOMMENDED.takeIf { recommendedOn },
    )
}

/** [suggestionsMenuPages] as entries of the title page's menu. */
@Composable
fun suggestionsMenuEntries(onOpen: (SuggestionsSeeAllScreen.Page) -> Unit): List<TitleMenuEntry> =
    suggestionsMenuPages().map { page ->
        TitleMenuEntry(
            id = page.menuId,
            title = stringResource(page.title),
            icon = page.icon,
            onClick = { onOpen(page) },
        )
    }

val SuggestionsSeeAllScreen.Page.title: StringResource
    get() = when (this) {
        SuggestionsSeeAllScreen.Page.SOURCE -> MR.strings.suggestions
        SuggestionsSeeAllScreen.Page.RECOMMENDED -> MR.strings.suggestions_recommendations
    }

val SuggestionsSeeAllScreen.Page.icon: ImageVector
    get() = when (this) {
        SuggestionsSeeAllScreen.Page.SOURCE -> MaterialSymbols.Rounded.Explore
        SuggestionsSeeAllScreen.Page.RECOMMENDED -> MaterialSymbols.RoundedFilled.Star
    }

/** Runs what a tap asked for: open a page, search, open a provider's site, toast. */
@Composable
fun SuggestionsEvents(viewModel: SuggestionsHost) {
    val navigator = LocalNavigator.currentOrThrow
    val context = LocalContext.current
    val uriHandler = LocalUriHandler.current
    LaunchedEffect(viewModel) {
        viewModel.eventFlow.collect { event ->
            when (event) {
                is SuggestionsEvent.OpenManga -> navigator.push(MangaScreen(event.mangaId, true))
                is SuggestionsEvent.OpenMedia ->
                    navigator.push(MediaDetailScreen(event.sourceId, event.url, event.title, event.cover))
                is SuggestionsEvent.SearchMedia -> navigator.push(AnimeQueryScreen(event.query))
                is SuggestionsEvent.BrowseMediaSource -> navigator.push(MediaSourceScreen(event.sourceId))
                is SuggestionsEvent.Search -> navigator.push(GlobalSearchScreen(event.query))
                is SuggestionsEvent.BrowseSource ->
                    navigator.push(BrowseSourceScreen(event.sourceId, event.query))
                is SuggestionsEvent.OpenUrl -> uriHandler.openUri(event.url)
                SuggestionsEvent.Added -> context.toast(MR.strings.suggestions_added_to_library)
            }
        }
    }
}

@Composable
fun recommendedSubtitle(): String =
    Suggestions.Provider.entries.map { providerName(it) }.joinToString(", ")

/**
 * The series page's Suggestions: one collapsible section with From <source> and Recommended. Nothing loads until it
 * is expanded and composed (the page's list only composes it when it is near the screen); collapsed or expanded is
 * remembered for every series.
 */
@Composable
fun SuggestionsSection(target: SuggestionsTarget) {
    val viewModel = rememberSuggestionsHost(target)
    val navigator = LocalNavigator.currentOrThrow
    val enabled by viewModel.enabled.collectAsState()
    val fromOn by viewModel.fromSourceOn.collectAsState()
    val recommendedOn by viewModel.recommendedOn.collectAsState()
    val expanded by viewModel.expanded.collectAsState()
    val info by viewModel.info.collectAsStateWithLifecycle()
    val source by viewModel.source.collectAsStateWithLifecycle()
    val recommended by viewModel.recommended.collectAsStateWithLifecycle()
    val library by viewModel.library.collectAsStateWithLifecycle()
    val lastAction by viewModel.lastAction.collectAsState()
    val english by viewModel.englishTitles.collectAsState()
    val working by viewModel.working.collectAsStateWithLifecycle()
    var sheet by remember { mutableStateOf<RecommendedCard?>(null) }

    val current = info ?: return
    if (!enabled || !current.searchable || (!fromOn && !recommendedOn)) return

    SuggestionsEvents(viewModel)
    LaunchedEffect(expanded, fromOn, recommendedOn) {
        if (expanded) viewModel.loadVisible()
    }

    SuggestionsContent(
        expanded = expanded,
        fromOn = fromOn,
        recommendedOn = recommendedOn,
        sourceName = current.sourceName,
        sourceId = current.sourceId,
        source = source,
        recommended = recommended,
        library = library,
        english = english,
        actions = SuggestionsActions(
            onToggle = viewModel::toggleExpanded,
            onSeeAllSource = { navigator.push(SuggestionsSeeAllScreen(target, SuggestionsSeeAllScreen.Page.SOURCE)) },
            onSeeAllRecommended = {
                navigator.push(SuggestionsSeeAllScreen(target, SuggestionsSeeAllScreen.Page.RECOMMENDED))
            },
            onRetrySource = viewModel::retrySource,
            onRetryRecommended = viewModel::retryRecommended,
            onOpenSource = viewModel::open,
            onAddSource = viewModel::addToLibrary.takeIf { viewModel.canAdd },
            onSearchSource = { viewModel.searchAll(it) },
            onOpenRecommended = { sheet = it },
        ),
    )

    sheet?.let { card ->
        RecommendationSheetFor(viewModel, card, current.sourceName, lastAction, english, working) { sheet = null }
    }
}

/** What the section does on a tap; the page wires them to the view model and the navigator. */
class SuggestionsActions(
    val onToggle: () -> Unit,
    val onSeeAllSource: () -> Unit,
    val onSeeAllRecommended: () -> Unit,
    val onRetrySource: () -> Unit,
    val onRetryRecommended: () -> Unit,
    val onOpenSource: (SourceCard) -> Unit,
    val onAddSource: ((SourceCard) -> Unit)?,
    val onSearchSource: (SourceCard) -> Unit,
    val onOpenRecommended: (RecommendedCard) -> Unit,
)

/** The section's header and rows for the given states. */
@Composable
fun SuggestionsContent(
    expanded: Boolean,
    fromOn: Boolean,
    recommendedOn: Boolean,
    sourceName: String,
    sourceId: Long,
    source: RowState<SourceCard>,
    recommended: RowState<RecommendedCard>,
    library: LibraryMarks,
    english: Boolean,
    actions: SuggestionsActions,
) {
    val rotation by animateFloatAsState(if (expanded) 90f else 0f, label = "chevron")
    val stateText = stringResource(
        if (expanded) MR.strings.suggestions_expanded else MR.strings.suggestions_collapsed,
    )

    Column(Modifier.animateContentSize()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .tvFocus(RoundedCornerShape(12.dp))
                .clickable(role = Role.Button, onClick = actions.onToggle)
                .semantics { stateDescription = stateText }
                .padding(start = 20.dp, end = 20.dp, top = 14.dp, bottom = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = stringResource(MR.strings.suggestions),
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.onBackground,
                modifier = Modifier.semantics { heading() },
            )
            Icon(
                imageVector = MaterialSymbols.Rounded.ChevronRight,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(20.dp).rotate(rotation),
            )
        }
        AnimatedVisibility(
            visible = expanded,
            enter = expandVertically() + fadeIn(),
            exit = shrinkVertically() + fadeOut(),
        ) {
            Column {
                if (fromOn) {
                    SourceRow(
                        sourceName = sourceName,
                        sourceId = sourceId,
                        state = source,
                        marks = library,
                        actions = actions,
                    )
                }
                if (fromOn && recommendedOn) RowSpacer()
                if (recommendedOn) {
                    RecommendedRow(
                        state = recommended,
                        marks = library,
                        english = english,
                        actions = actions,
                    )
                }
            }
        }
    }
}

@Composable
fun RecommendationSheetFor(
    viewModel: SuggestionsHost,
    card: RecommendedCard,
    sourceName: String,
    lastAction: String,
    english: Boolean,
    working: Boolean,
    onDismiss: () -> Unit,
) {
    RecommendationSheet(
        card = card,
        title = card.displayTitle(english),
        sourceName = sourceName,
        lastAction = lastAction,
        modeName = stringResource(
            if (viewModel.kind ==
                SuggestionKind.ANIME
            ) {
                MR.strings.suggestions_mode_anime
            } else {
                MR.strings.suggestions_mode_manga
            },
        ),
        working = working,
        onOpenInSource = {
            viewModel.openInSource(card)
            onDismiss()
        },
        onSearchAll = {
            viewModel.searchAll(card)
            onDismiss()
        },
        onView = { provider ->
            viewModel.view(card, provider)
            onDismiss()
        },
        onDismiss = onDismiss,
    )
}

@Composable
private fun SourceRow(
    sourceName: String,
    sourceId: Long,
    state: RowState<SourceCard>,
    marks: LibraryMarks,
    actions: SuggestionsActions,
) {
    SuggestionRowHeader(
        title = stringResource(MR.strings.suggestions_from_source, sourceName),
        subtitle = stringResource(MR.strings.suggestions_from_source_subtitle),
        onSeeAll = actions.onSeeAllSource.takeIf { state is RowState.Loaded },
    )
    when (state) {
        RowState.Idle, RowState.Loading -> SuggestionSkeletonRow()
        is RowState.Loaded -> SourceCardsRow(
            cards = state.items,
            marks = marks,
            sourceId = sourceId,
            onOpen = actions.onOpenSource,
            onAdd = actions.onAddSource,
            onSearchAll = actions.onSearchSource,
        )
        RowState.Empty -> SuggestionNote(stringResource(MR.strings.suggestions_empty_source, sourceName))
        RowState.Failed -> SuggestionNote(
            stringResource(MR.strings.suggestions_failed_source, sourceName),
            onRetry = actions.onRetrySource,
        )
    }
}

@Composable
private fun RecommendedRow(
    state: RowState<RecommendedCard>,
    marks: LibraryMarks,
    english: Boolean,
    actions: SuggestionsActions,
) {
    SuggestionRowHeader(
        title = stringResource(MR.strings.suggestions_recommended),
        subtitle = recommendedSubtitle(),
        onSeeAll = actions.onSeeAllRecommended.takeIf { state is RowState.Loaded },
    )
    when (state) {
        RowState.Idle, RowState.Loading -> SuggestionSkeletonRow()
        is RowState.Loaded -> {
            RecommendedCardsRow(state.items.take(Suggestions.ROW_CAP), marks, english, actions.onOpenRecommended)
            if (state.failed.isNotEmpty()) {
                SuggestionNote(providerFailureText(state.failed), onRetry = actions.onRetryRecommended)
            }
        }
        RowState.Empty -> SuggestionNote(stringResource(MR.strings.suggestions_empty_recommended))
        RowState.Failed -> SuggestionNote(
            stringResource(MR.strings.suggestions_failed_recommended),
            onRetry = actions.onRetryRecommended,
        )
    }
}
