package mihon.feature.novels.ui

import android.content.res.Configuration
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.network.resilience.SourceResilience
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import mihon.feature.media.ui.MediaMode
import mihon.feature.novels.NovelFilterDefinition
import mihon.feature.novels.NovelFilters
import mihon.feature.novels.NovelPluginImage
import mihon.feature.sources.browse.SourceLanguageSwitch
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.FilterList
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.components.sourceGridColumns
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.theme.GroupedSection
import yorin.designsystem.components.YorinTextField
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/** One plugin's listing: Popular, Latest and Search, with the plugin's filters in a sheet. */
class NovelSourceScreen(private val sourceId: Long) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val viewModel = assistedMetroViewModel<NovelSourceViewModel, NovelSourceViewModel.Factory> { create(sourceId) }
        val state by viewModel.state.collectAsStateWithLifecycle()
        val snackbar = remember { SnackbarHostState() }
        var filtering by rememberSaveable { mutableStateOf(false) }
        var openedSettings by rememberSaveable { mutableStateOf(false) }
        val grid = rememberLazyGridState()

        LaunchedEffect(Unit) {
            viewModel.events.collect { event ->
                when (event) {
                    is NovelSourceViewModel.Event.Open -> appNavigator.push(Route.NovelDetail(event.novelId))
                    is NovelSourceViewModel.Event.Failed -> snackbar.showSnackbar(event.message)
                }
            }
        }
        // Back from the plugin's settings: the listing is read again with the saved values.
        LifecycleResumeEffect(Unit) {
            if (openedSettings) {
                openedSettings = false
                viewModel.reload()
            }
            onPauseOrDispose {}
        }
        LaunchedEffect(grid) {
            snapshotFlow {
                val last = grid.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
                last >= grid.layoutInfo.totalItemsCount - 6
            }.collect { nearEnd -> if (nearEnd) viewModel.loadMore() }
        }

        Scaffold(
            topBar = {
                AppBar(
                    title = state.name.ifBlank { stringResource(MR.strings.novels_title) },
                    navigateUp = navigator::pop,
                    titleExtra = {
                        SourceLanguageSwitch(MediaMode.NOVELS, sourceId) {
                            navigator.replace(NovelSourceScreen(it))
                        }
                    },
                    actions = {
                        val menu = buildList<AppBar.AppBarAction> {
                            if (state.definitions.isNotEmpty()) {
                                add(
                                    AppBar.Action(
                                        title = stringResource(MR.strings.action_filter),
                                        icon = MaterialSymbols.Rounded.FilterList,
                                        badge = state.activeFilters > 0,
                                        onClick = { filtering = true },
                                    ),
                                )
                            }
                            if (state.site.isNotBlank()) {
                                add(
                                    AppBar.OverflowAction(
                                        title = stringResource(MR.strings.action_open_in_web_view),
                                        icon = MaterialSymbols.Rounded.Public,
                                        onClick = { appNavigator.push(Route.WebView(state.site, state.name)) },
                                    ),
                                )
                            }
                            if (state.hasSettings) {
                                add(
                                    AppBar.OverflowAction(
                                        title = stringResource(MR.strings.action_settings),
                                        onClick = {
                                            openedSettings = true
                                            navigator.push(NovelPluginSettingsScreen(sourceId))
                                        },
                                    ),
                                )
                            }
                        }
                        if (menu.isNotEmpty()) AppBarActions(menu)
                    },
                )
            },
            snackbarHost = { SnackbarHost(snackbar) },
        ) { padding ->
            Column(Modifier.padding(top = padding.calculateTopPadding())) {
                SegmentedPicker(
                    options = listOf(
                        stringResource(MR.strings.novels_popular),
                        stringResource(MR.strings.novels_latest),
                        stringResource(MR.strings.action_search),
                    ),
                    selectedIndex = state.listing.ordinal,
                    onSelect = { viewModel.setListing(NovelListing.entries[it]) },
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                )
                if (state.listing == NovelListing.SEARCH) {
                    var text by rememberSaveable { mutableStateOf(state.query) }
                    IosSearchField(
                        query = text,
                        onQueryChange = { text = it },
                        placeholder = stringResource(MR.strings.novels_search_placeholder),
                        onSearch = viewModel::search,
                    )
                }
                when {
                    state.loading -> NovelGridSkeleton(browse = true)
                    state.error != null -> NovelErrorState(
                        error = state.error!!,
                        site = state.site,
                        onRetry = viewModel::reload,
                        onPassed = { host, agent -> viewModel.challengePassed(host, agent) },
                    )
                    state.items.isEmpty() -> {
                        val hint = state.listing != NovelListing.SEARCH || state.query.isNotBlank()
                        val listState = SourceResilience.listState(1, 0, state.site.isNotBlank())
                        val checkSite = hint && listState.kind == SourceResilience.ListKind.EmptyFirstPage
                        EmptyScreen(
                            message = stringResource(
                                when {
                                    checkSite -> MR.strings.source_empty_check_in_webview
                                    state.listing == NovelListing.SEARCH && state.query.isBlank() ->
                                        MR.strings.novels_search_hint
                                    else -> MR.strings.novels_no_results
                                },
                            ),
                            icon = MaterialSymbols.Rounded.Book,
                            actions = if (checkSite) {
                                listOf(
                                    EmptyScreenAction(
                                        stringRes = MR.strings.action_retry,
                                        icon = MaterialSymbols.Rounded.Refresh,
                                        onClick = viewModel::reload,
                                    ),
                                    EmptyScreenAction(
                                        stringRes = MR.strings.action_open_in_web_view,
                                        icon = MaterialSymbols.Rounded.Public,
                                        onClick = { appNavigator.push(Route.WebView(state.site, state.name)) },
                                    ),
                                )
                            } else {
                                null
                            },
                        )
                    }
                    else -> LazyVerticalGrid(
                        state = grid,
                        columns = sourceGridColumns(
                            viewModel.columns(
                                LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE,
                            ),
                        ),
                        // The manga source grid: 8 dp margin, 4 dp gaps.
                        contentPadding = PaddingValues(
                            start = 8.dp,
                            end = 8.dp,
                            bottom = padding.calculateBottomPadding() + 8.dp,
                        ),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        items(state.items, key = { it.path }) { item ->
                            NovelPosterCell(
                                title = item.name,
                                cover = NovelPluginImage.of(item.cover),
                                onClick = { viewModel.open(item) },
                                catalog = rememberCatalogCover(sourceId, item.path, item.name),
                            )
                        }
                        if (state.loadingMore) {
                            item(span = { GridItemSpan(maxLineSpan) }) {
                                Row(
                                    Modifier.fillMaxWidth().padding(16.dp),
                                    horizontalArrangement = Arrangement.Center,
                                ) {
                                    CircularProgressIndicator(Modifier.heightIn(max = 28.dp), strokeWidth = 2.dp)
                                }
                            }
                        }
                    }
                }
            }
        }

        if (filtering) {
            NovelFilterSheet(
                definitions = state.definitions,
                values = state.filterValues,
                onDismiss = { filtering = false },
                onApply = {
                    filtering = false
                    viewModel.setFilters(it)
                },
            )
        }
    }
}

/** The plugin's filters: pickers, switches, checkbox groups (include and exclude) and text fields. */
@Composable
private fun NovelFilterSheet(
    definitions: List<NovelFilterDefinition>,
    values: Map<String, JsonElement>,
    onDismiss: () -> Unit,
    onApply: (Map<String, JsonElement>) -> Unit,
) {
    var draft by remember { mutableStateOf(values) }
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(vertical = 20.dp)) {
            Text(
                text = stringResource(MR.strings.action_filter),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            definitions.forEach { definition ->
                val value = draft[definition.key] ?: definition.defaultValue
                val set: (JsonElement) -> Unit = { draft = draft + (definition.key to it) }
                when (definition.kind) {
                    NovelFilterDefinition.Kind.TOGGLE -> GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
                        GroupedSwitchRow(
                            title = definition.label,
                            checked = (value as? JsonPrimitive)?.booleanOrNull == true,
                            onCheckedChange = { set(JsonPrimitive(it)) },
                        )
                    }
                    NovelFilterDefinition.Kind.TEXT -> YorinTextField(
                        value = (value as? JsonPrimitive)?.contentOrNull.orEmpty(),
                        onValueChange = { set(JsonPrimitive(it)) },
                        label = definition.label,
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
                    )
                    NovelFilterDefinition.Kind.PICKER -> GroupedSection(
                        header = definition.label,
                        modifier = Modifier.padding(top = 12.dp),
                    ) {
                        val current = (value as? JsonPrimitive)?.contentOrNull
                        definition.options.forEachIndexed { index, option ->
                            if (index > 0) GroupedDivider()
                            OptionRow(option.label, selected = option.value == current) {
                                set(JsonPrimitive(option.value))
                            }
                        }
                    }
                    NovelFilterDefinition.Kind.CHECKBOX -> GroupedSection(
                        header = definition.label,
                        modifier = Modifier.padding(top = 12.dp),
                    ) {
                        val current = NovelFilters.list(value)
                        definition.options.forEachIndexed { index, option ->
                            if (index > 0) GroupedDivider()
                            OptionRow(option.label, selected = option.value in current) {
                                val next = if (option.value in
                                    current
                                ) {
                                    current - option.value
                                } else {
                                    current + option.value
                                }
                                set(JsonArray(next.map(::JsonPrimitive)))
                            }
                        }
                    }
                    NovelFilterDefinition.Kind.EXCLUDABLE -> GroupedSection(
                        header = definition.label,
                        modifier = Modifier.padding(top = 12.dp),
                    ) {
                        val include = NovelFilters.list((value as? JsonObject)?.get("include"))
                        val exclude = NovelFilters.list((value as? JsonObject)?.get("exclude"))
                        definition.options.forEachIndexed { index, option ->
                            if (index > 0) GroupedDivider()
                            val mark = when (option.value) {
                                in include -> "+"
                                in exclude -> "−"
                                else -> null
                            }
                            OptionRow(option.label, selected = false, mark = mark) {
                                // Off, then include, then exclude.
                                val (nextInclude, nextExclude) = when (option.value) {
                                    in include -> (include - option.value) to (exclude + option.value)
                                    in exclude -> include to (exclude - option.value)
                                    else -> (include + option.value) to exclude
                                }
                                set(
                                    buildJsonObject {
                                        put("include", JsonArray(nextInclude.map(::JsonPrimitive)))
                                        put("exclude", JsonArray(nextExclude.map(::JsonPrimitive)))
                                    },
                                )
                            }
                        }
                    }
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 16.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                TextButton(
                    onClick = { draft = definitions.associate { it.key to it.defaultValue } },
                    modifier = Modifier.heightIn(min = 48.dp),
                ) {
                    Text(stringResource(MR.strings.action_reset))
                }
                TextButton(onClick = { onApply(draft) }, modifier = Modifier.heightIn(min = 48.dp)) {
                    Text(stringResource(MR.strings.action_apply))
                }
            }
        }
    }
}

@Composable
private fun OptionRow(label: String, selected: Boolean, mark: String? = null, onClick: () -> Unit) {
    GroupedRow(
        title = label,
        chevron = false,
        trailing = {
            when {
                selected -> Icon(MaterialSymbols.Rounded.Check, null, tint = novelAccentText())
                mark != null -> Text(mark, color = novelAccentText(), style = MaterialTheme.typography.titleMedium)
            }
        },
        onClick = onClick,
    )
}
