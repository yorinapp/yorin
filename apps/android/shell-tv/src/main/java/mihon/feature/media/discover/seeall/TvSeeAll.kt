package mihon.feature.media.discover.seeall

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Border
import androidx.tv.material3.Button
import androidx.tv.material3.ButtonDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.tv.TvBackground
import mihon.feature.tv.TvButton
import mihon.feature.tv.TvCard
import mihon.feature.tv.TvChoicePanel
import mihon.feature.tv.TvDimens
import mihon.feature.tv.TvItem
import mihon.feature.tv.TvPlaceholderCard
import mihon.feature.tv.TvTheme
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.CloudOff
import mihon.icons.materialsymbols.rounded.FilterList
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.theme.YorinFocusTokens

/** See all with the remote: filters over a D-pad grid, each filter opening a side panel that Back closes. */
@Composable
fun TvSeeAll(
    title: String,
    state: SeeAllViewModel.State,
    viewModel: SeeAllViewModel,
    open: (Any) -> Unit,
    onBack: () -> Unit,
) {
    TvTheme {
        var panel by rememberSaveable { mutableStateOf<SeeAllCapsule.Key?>(null) }
        val grid = rememberLazyGridState()
        val scrolled by remember { derivedStateOf { grid.firstVisibleItemIndex > 0 } }
        // The poster last focused, which takes focus again on the way back from its title.
        var lastKey by rememberSaveable { mutableStateOf<String?>(null) }
        var enteredGrid by rememberSaveable { mutableStateOf(false) }
        val posterFocus = remember { FocusRequester() }
        val filterFocus = remember { FocusRequester() }
        val accent = MaterialTheme.colorScheme.primary
        val hasPosters = state.items.isNotEmpty()

        LaunchedEffect(hasPosters, state.capsules.isNotEmpty()) {
            withFrameNanos {}
            if (hasPosters && runCatching { posterFocus.requestFocus() }.getOrDefault(false)) {
                enteredGrid = true
            } else if (!enteredGrid) {
                runCatching { filterFocus.requestFocus() }
            }
        }

        Box(
            Modifier
                .fillMaxSize()
                .background(TvBackground)
                .background(Brush.radialGradient(listOf(accent.copy(alpha = 0.14f), Color.Transparent))),
        ) {
            Column(Modifier.fillMaxSize()) {
                Column(
                    Modifier.padding(
                        start = YorinFocusTokens.SafeHorizontal,
                        end = YorinFocusTokens.SafeHorizontal,
                        top = YorinFocusTokens.SafeVertical,
                    ),
                ) {
                    val subtitle = listOfNotNull(
                        state.filters.year?.toString().takeIf { scrolled },
                        state.sourceName.ifBlank { null },
                    ).joinToString(" · ")
                    if (!scrolled) {
                        Text(
                            text = stringResource(
                                if (state.moviesAndShows) {
                                    MR.strings.media_mode_movies_tv
                                } else {
                                    MR.strings.media_mode_anime
                                },
                            ) + " › " + stringResource(MR.strings.discover_title),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        Text(
                            title,
                            style = if (scrolled) {
                                MaterialTheme.typography.titleLarge
                            } else {
                                MaterialTheme.typography.headlineLarge
                            },
                            modifier = Modifier.alignByBaseline(),
                        )
                        Text(
                            subtitle,
                            style = MaterialTheme.typography.bodyLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.alignByBaseline(),
                        )
                    }
                    if (!scrolled && state.capsules.isNotEmpty()) {
                        Row(
                            Modifier.padding(top = 16.dp).focusGroup(),
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            state.capsules.forEachIndexed { index, capsule ->
                                TvCapsule(
                                    capsule,
                                    onClick = { panel = capsule.key },
                                    modifier = if (index == 0) Modifier.focusRequester(filterFocus) else Modifier,
                                )
                            }
                            if (state.filters.narrowed) {
                                TvButton(stringResource(MR.strings.see_all_clear), null, onClick = {
                                    runCatching { filterFocus.requestFocus() }
                                    viewModel.clear()
                                })
                            }
                        }
                    }
                }
                when {
                    state.items.isEmpty() && state.error != null -> TvNotice(
                        icon = MaterialSymbols.Rounded.CloudOff,
                        title = stringResource(MR.strings.discover_row_failed, title),
                        hint = stringResource(MR.strings.see_all_error_hint, state.sourceName),
                        action = stringResource(MR.strings.action_retry),
                        onAction = viewModel::retry,
                        onBack = onBack,
                        focus = filterFocus.takeIf { state.capsules.isEmpty() },
                    )
                    state.items.isEmpty() && !state.loading && !state.more -> TvNotice(
                        icon = MaterialSymbols.Rounded.FilterList,
                        title = stringResource(
                            if (state.filters.narrowed) MR.strings.see_all_empty else MR.strings.no_results_found,
                        ),
                        hint = stringResource(MR.strings.see_all_empty_hint).takeIf { state.filters.narrowed },
                        action = stringResource(MR.strings.see_all_clear).takeIf { state.filters.narrowed },
                        onAction = {
                            runCatching { filterFocus.requestFocus() }
                            viewModel.clear()
                        },
                        onBack = onBack,
                        focus = filterFocus.takeIf { state.capsules.isEmpty() },
                    )
                    else -> LazyVerticalGrid(
                        columns = GridCells.FixedSize(TvDimens.PosterWidth),
                        state = grid,
                        modifier = Modifier.fillMaxSize(),
                        // Room for the focused card's growth and glow.
                        contentPadding = PaddingValues(
                            start = YorinFocusTokens.SafeHorizontal,
                            end = YorinFocusTokens.SafeHorizontal,
                            top = 20.dp,
                            bottom = YorinFocusTokens.SafeVertical,
                        ),
                        horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
                        verticalArrangement = Arrangement.spacedBy(24.dp),
                    ) {
                        itemsIndexed(state.items, key = { _, item -> seeAllKey(item) }) { index, item ->
                            if (index >= state.items.size - LOAD_AHEAD) {
                                LaunchedEffect(state.items.size) { viewModel.loadMore() }
                            }
                            val poster = seeAllPoster(item)
                            val isTarget = poster.key == lastKey ||
                                (index == 0 && state.items.none { seeAllKey(it) == lastKey })
                            TvCard(
                                TvItem(
                                    key = poster.key,
                                    title = poster.title,
                                    image = poster.cover,
                                    accent = (item as? CatalogMedia)?.let { accent },
                                    onClick = { open(item) },
                                ),
                                width = TvDimens.PosterWidth,
                                wide = false,
                                onFocus = {
                                    lastKey = poster.key
                                    enteredGrid = true
                                },
                                modifier = if (isTarget) Modifier.focusRequester(posterFocus) else Modifier,
                            )
                        }
                        if (state.loading) {
                            items(if (state.items.isEmpty()) 12 else 5) {
                                TvPlaceholderCard(TvDimens.PosterWidth, wide = false)
                            }
                        } else if (state.error != null || !state.more) {
                            item(span = { GridItemSpan(maxLineSpan) }) {
                                Row(
                                    Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterHorizontally),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        text = if (state.error != null) {
                                            stringResource(MR.strings.discover_row_failed, title)
                                        } else {
                                            pluralStringResource(
                                                MR.plurals.see_all_end,
                                                state.items.size,
                                                state.items.size,
                                            )
                                        },
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                    if (state.error != null) {
                                        TvButton(stringResource(MR.strings.action_retry), null, viewModel::retry)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        val capsule = state.capsules.firstOrNull { it.key == panel }
        if (capsule != null) {
            val any = stringResource(MR.strings.discover_filter_any)
            val choices = listOfNotNull(("" to any).takeIf { capsule.allowsAny }) +
                capsule.options.map { it.value to optionLabel(capsule.key, it.value, it) }
            TvChoicePanel(
                title = capsuleName(capsule.key),
                choices = choices,
                current = capsule.selected.orEmpty(),
                onDismissRequest = { panel = null },
                eyebrow = title,
            ) { value ->
                panel = null
                viewModel.pick(capsule.key, value.ifEmpty { null })
            }
        }
    }
}

/** "Genre: Any ▾": accent tint and outline once a filter is set, white while focused. */
@Composable
private fun TvCapsule(capsule: SeeAllCapsule, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val accent = MaterialTheme.colorScheme.primary
    val set = capsule.selected != null &&
        capsule.key != SeeAllCapsule.Key.SORT &&
        capsule.key != SeeAllCapsule.Key.KIND
    Button(
        onClick = onClick,
        modifier = modifier,
        colors = ButtonDefaults.colors(
            containerColor = if (set) accent.copy(alpha = 0.22f) else Color.White.copy(alpha = 0.1f),
            contentColor = MaterialTheme.colorScheme.onSurface,
            focusedContainerColor = Color.White,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
        border = ButtonDefaults.border(
            border = if (set) Border(BorderStroke(2.dp, accent)) else Border.None,
            focusedBorder = Border.None,
        ),
        contentPadding = PaddingValues(horizontal = 22.dp, vertical = 11.dp),
    ) {
        val name = capsuleName(capsule.key)
        val value = capsule.selectedLabel() ?: stringResource(MR.strings.discover_filter_any)
        Text(
            buildAnnotatedString {
                append("$name: ")
                withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(value) }
            },
            style = MaterialTheme.typography.labelLarge,
        )
        Spacer(Modifier.width(6.dp))
        Icon(MaterialSymbols.Rounded.KeyboardArrowDown, contentDescription = null, modifier = Modifier.size(18.dp))
    }
}

/** The empty and error states, with Back beside their action. */
@Composable
private fun TvNotice(
    icon: ImageVector,
    title: String,
    hint: String?,
    action: String?,
    onAction: () -> Unit,
    onBack: () -> Unit,
    /** Set when there are no filters to hold focus: the first button takes it. */
    focus: FocusRequester?,
) {
    val own = remember { FocusRequester() }
    val first = focus ?: own
    var focused by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        withFrameNanos {}
        if (!focused) runCatching { first.requestFocus() }
    }
    Column(
        Modifier.fillMaxSize().padding(top = TvDimens.EmptyTopInline),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(icon, null, Modifier.size(56.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(16.dp))
        Text(title, style = MaterialTheme.typography.headlineMedium)
        if (hint != null) {
            Spacer(Modifier.height(10.dp))
            Text(
                hint,
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 560.dp),
            )
        }
        Row(
            Modifier.padding(top = 20.dp).onFocusChanged { focused = it.hasFocus },
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            if (action != null) TvButton(action, null, onAction, Modifier.focusRequester(first))
            TvButton(
                stringResource(MR.strings.action_webview_back),
                null,
                onBack,
                if (action == null) Modifier.focusRequester(first) else Modifier,
            )
        }
    }
}

private const val LOAD_AHEAD = 10
