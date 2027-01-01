package mihon.feature.media.discover.seeall

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.util.Screen
import mihon.app.di.appGraph
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.ui.CatalogInfoScreen
import mihon.feature.media.ui.MediaPosterCell
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.CloudOff
import mihon.icons.materialsymbols.rounded.FilterList
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource

fun interface SeeAllTvRenderer {
    @Composable
    fun Render(
        title: String,
        state: SeeAllViewModel.State,
        viewModel: SeeAllViewModel,
        onOpen: (Any) -> Unit,
        onBack: () -> Unit,
    )
}

/** See all for a Home or Discover row: its full list as a poster grid with the filters its source has. */
class SeeAllScreen(private val title: String, private val source: SeeAllSource) : Screen() {

    @Composable
    override fun Content() {
        val context = androidx.compose.ui.platform.LocalContext.current
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = assistedMetroViewModel<SeeAllViewModel, SeeAllViewModel.Factory> { create(source) }
        val state by viewModel.state.collectAsStateWithLifecycle()
        val open = rememberSeeAllOpener(viewModel.originAddon)
        val tvRenderer = remember(context) { context.appGraph.seeAllTvRenderer }
        if (tvRenderer != null) {
            tvRenderer.Render(title, state, viewModel, open, onBack = navigator::pop)
            return
        }
        Scaffold(
            topBar = {
                AppBar(
                    title = title,
                    navigateUp = navigator::pop,
                    bottomContent = if (state.capsules.isEmpty()) {
                        null
                    } else {
                        { FilterBar(state, onPick = viewModel::pick, onClear = viewModel::clear) }
                    },
                )
            },
        ) { padding ->
            Box(Modifier.padding(padding).fillMaxSize()) {
                when {
                    state.items.isEmpty() && state.error != null -> Notice(
                        icon = MaterialSymbols.Rounded.CloudOff,
                        title = stringResource(MR.strings.discover_row_failed, title),
                        hint = stringResource(MR.strings.see_all_error_hint, state.sourceName),
                        action = stringResource(MR.strings.action_retry),
                        onAction = viewModel::retry,
                    )
                    state.items.isEmpty() && !state.loading && !state.more -> if (state.filters.narrowed) {
                        Notice(
                            icon = MaterialSymbols.Rounded.FilterList,
                            title = stringResource(MR.strings.see_all_empty),
                            hint = stringResource(MR.strings.see_all_empty_hint),
                            action = stringResource(MR.strings.see_all_clear),
                            onAction = viewModel::clear,
                        )
                    } else {
                        Notice(
                            icon = MaterialSymbols.Rounded.FilterList,
                            title = stringResource(MR.strings.no_results_found),
                        )
                    }
                    // New filters are a new list, which starts at the top.
                    else -> key(state.filters) { Grid(state, viewModel, open) }
                }
            }
        }
    }

    @Composable
    private fun Grid(state: SeeAllViewModel.State, viewModel: SeeAllViewModel, open: (Any) -> Unit) {
        val navigator = LocalNavigator.currentOrThrow
        LazyVerticalGrid(
            columns = GridCells.Adaptive(104.dp),
            contentPadding = PaddingValues(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxSize(),
        ) {
            itemsIndexed(state.items, key = { _, item -> seeAllKey(item) }) { index, item ->
                if (index >= state.items.size - LOAD_AHEAD) {
                    LaunchedEffect(state.items.size) { viewModel.loadMore() }
                }
                val poster = seeAllPoster(item)
                MediaPosterCell(
                    title = poster.title,
                    cover = poster.cover,
                    subtitle = poster.subtitle,
                    onClick = { open(item) },
                    onLongClick = (item as? CatalogMedia)?.let { { navigator.push(CatalogInfoScreen(it)) } },
                )
            }
            if (state.loading) {
                items(if (state.items.isEmpty()) 12 else 3) { SkeletonPoster() }
            } else if (state.error != null || !state.more) {
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Column(
                        Modifier.fillMaxWidth().padding(16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(
                            text = if (state.error != null) {
                                stringResource(MR.strings.discover_row_failed, title)
                            } else {
                                pluralStringResource(MR.plurals.see_all_end, state.items.size, state.items.size)
                            },
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (state.error != null) {
                            TextButton(onClick = viewModel::retry) { Text(stringResource(MR.strings.action_retry)) }
                        }
                    }
                }
            }
        }
    }

    private companion object {
        const val LOAD_AHEAD = 8
    }
}

/** [seeAllPoster]'s key, which a lazy grid needs outside composition. */
fun seeAllKey(item: Any): String = when (item) {
    is CatalogMedia -> "anilist:${item.id}"
    is mihon.feature.media.stremio.StremioMetaPreview -> "${item.type}:${item.id}"
    is mihon.feature.media.tracking.tv.TvRec -> "rec:${item.kind}:${item.traktId ?: item.imdbId ?: item.title}"
    else -> item.toString()
}

@Composable
private fun FilterBar(
    state: SeeAllViewModel.State,
    onPick: (SeeAllCapsule.Key, String?) -> Unit,
    onClear: () -> Unit,
) {
    var sheet by rememberSaveable { mutableStateOf(false) }
    Column {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (state.filters.narrowed) {
                val clear = stringResource(MR.strings.see_all_clear)
                // Not an IconButton: its 48 dp touch target would draw the circle over the first capsule.
                Box(
                    modifier = Modifier
                        .size(34.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f))
                        .clickable(role = Role.Button, onClick = onClear)
                        .semantics { contentDescription = clear },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(MaterialSymbols.Rounded.Close, null, Modifier.size(18.dp))
                }
            }
            state.capsules.forEach { capsule ->
                var menu by remember { mutableStateOf(false) }
                Box {
                    val inSheet = capsule.key == SeeAllCapsule.Key.GENRE
                    Capsule(capsule) { if (inSheet) sheet = true else menu = true }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        val pick: (String?) -> Unit = {
                            menu = false
                            onPick(capsule.key, it)
                        }
                        if (capsule.allowsAny) {
                            DropdownMenuItem(
                                text = { Text(stringResource(MR.strings.discover_filter_any)) },
                                onClick = { pick(null) },
                            )
                        }
                        capsule.options.forEach { option ->
                            DropdownMenuItem(
                                text = { Text(optionLabel(capsule.key, option.value, option)) },
                                onClick = { pick(option.value) },
                            )
                        }
                    }
                }
            }
        }
        HorizontalDivider(thickness = 0.5.dp)
    }

    val genre = state.capsules.firstOrNull { it.key == SeeAllCapsule.Key.GENRE }
    if (sheet && genre != null) {
        GenreSheet(genre, onDismissRequest = { sheet = false }) {
            sheet = false
            onPick(genre.key, it)
        }
    }
}

@Composable
private fun Capsule(capsule: SeeAllCapsule, onClick: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val tinted = capsule.key == SeeAllCapsule.Key.SORT
    val set = capsule.selected != null && !tinted && capsule.key != SeeAllCapsule.Key.KIND
    val background: Color
    val content: Color
    when {
        set -> {
            background = colors.primary
            content = colors.onPrimary
        }
        tinted -> {
            background = colors.primary.copy(alpha = 0.12f)
            content = colors.primary
        }
        else -> {
            background = colors.onSurface.copy(alpha = 0.06f)
            content = colors.onSurface
        }
    }
    Row(
        modifier = Modifier
            .heightIn(min = 34.dp)
            .clip(CircleShape)
            .background(background)
            .clickable(role = Role.DropdownList, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = capsule.selectedLabel() ?: capsuleName(capsule.key),
            style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.SemiBold,
            color = content,
        )
        Icon(MaterialSymbols.Rounded.KeyboardArrowDown, null, Modifier.size(16.dp), tint = content)
    }
}

@Composable
private fun GenreSheet(capsule: SeeAllCapsule, onDismissRequest: () -> Unit, onPick: (String?) -> Unit) {
    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        Column(Modifier.padding(top = 12.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(start = 24.dp, end = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    stringResource(MR.strings.discover_filter_genre),
                    style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.weight(1f),
                )
                if (capsule.allowsAny) {
                    TextButton(onClick = { onPick(null) }) { Text(stringResource(MR.strings.discover_filter_any)) }
                }
            }
            val any = stringResource(MR.strings.discover_filter_any)
            val choices = listOfNotNull(SeeAllCapsule.Option("", any).takeIf { capsule.allowsAny }) + capsule.options
            LazyColumn(Modifier.heightIn(max = 560.dp)) {
                items(choices, key = { it.value }) { option ->
                    val selected = capsule.selected.orEmpty() == option.value
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(52.dp)
                            .selectable(selected = selected, role = Role.RadioButton) {
                                onPick(option.value.ifEmpty { null })
                            }
                            .padding(horizontal = 24.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(selected = selected, onClick = null)
                        Spacer(Modifier.width(16.dp))
                        Text(
                            option.label ?: option.value,
                            style = MaterialTheme.typography.bodyLarge,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

/** A poster's shape, pulsing while its page loads. */
@Composable
private fun SkeletonPoster() {
    val transition = rememberInfiniteTransition(label = "skeleton")
    val alpha by transition.animateFloat(
        initialValue = 0.45f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(850), RepeatMode.Reverse),
        label = "pulse",
    )
    val color = MaterialTheme.colorScheme.surfaceContainerHighest
    Column(Modifier.padding(4.dp).alpha(alpha)) {
        Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f).clip(RoundedCornerShape(8.dp)).background(color))
        Spacer(Modifier.height(8.dp))
        Box(Modifier.fillMaxWidth(0.8f).height(10.dp).clip(CircleShape).background(color))
        Spacer(Modifier.height(6.dp))
        Box(Modifier.fillMaxWidth(0.5f).height(9.dp).clip(CircleShape).background(color))
    }
}

/** The empty and error states. */
@Composable
private fun Notice(
    icon: ImageVector,
    title: String,
    hint: String? = null,
    action: String? = null,
    onAction: () -> Unit = {},
) {
    Column(
        modifier = Modifier.fillMaxSize().padding(horizontal = 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Icon(icon, null, Modifier.size(44.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(14.dp))
        Text(
            title,
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center,
        )
        if (hint != null) {
            Spacer(Modifier.height(8.dp))
            Text(
                hint,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
        }
        if (action != null) {
            Spacer(Modifier.height(22.dp))
            Button(onClick = onAction) { Text(action) }
        }
    }
}
