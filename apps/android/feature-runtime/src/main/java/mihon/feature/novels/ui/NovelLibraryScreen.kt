package mihon.feature.novels.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.tachiyomi.ui.main.LaunchReadyHost
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.novels.NovelLibraryFilter
import mihon.feature.novels.NovelLibraryLogic
import mihon.feature.novels.NovelLibrarySort
import mihon.feature.novels.NovelPageState
import mihon.feature.sources.SourceKind
import mihon.feature.updateerrors.UpdateErrorsScreen
import mihon.feature.updateerrors.rememberUpdateErrorCount
import mihon.feature.updateerrors.updateErrorsActionTitle
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Autorenew
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Delete
import mihon.icons.materialsymbols.rounded.Folder
import mihon.icons.materialsymbols.rounded.Keep
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.Sync
import mihon.icons.materialsymbols.rounded.Tune
import mihon.icons.materialsymbols.roundedfilled.Keep
import mihon.icons.materialsymbols.roundedfilled.Warning
import shiori.domain.novel.model.LibraryNovel
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.PullRefresh
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.LocalDeviceCapabilities
import yorin.navigation.Route

private const val EPUB_MIME = "application/epub+zip"
private const val PDF_MIME = "application/pdf"

/** The Library tab in Novels mode: a cover grid with progress, filter chips and categories. */
@Composable
fun NovelLibraryScreen() {
    val navigator = LocalNavigator.currentOrThrow
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    val context = LocalContext.current
    val caps = LocalDeviceCapabilities.current
    val viewModel = metroViewModel<NovelLibraryViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val preferences = remember { context.appGraph.novelPreferences }
    val snackbar = remember { SnackbarHostState() }
    var sortSheet by rememberSaveable { mutableStateOf(false) }
    var menuFor by remember { mutableStateOf<LibraryNovel?>(null) }
    val sort by preferences.librarySort.collectAsState()
    val descending by preferences.librarySortDescending.collectAsState()

    val scope = rememberCoroutineScope()
    val updatingLibrary = stringResource(MR.strings.updating_library)
    val updatingCategory = stringResource(MR.strings.updating_category)
    val noEntries = stringResource(MR.strings.information_no_entries_found)

    LaunchedEffect(Unit) { (context as? LaunchReadyHost)?.ready = true }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let(viewModel::import)
    }
    val importEpub: () -> Unit = {
        try {
            picker.launch(arrayOf(EPUB_MIME, PDF_MIME, "application/octet-stream"))
        } catch (_: ActivityNotFoundException) {
            context.toast(if (!caps.hasFilePicker) MR.strings.tv_no_file_picker else MR.strings.file_picker_error)
        }
    }

    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                is NovelLibraryViewModel.Event.Imported ->
                    snackbar.showSnackbar(context.stringResource(MR.strings.novels_imported, event.title))
                is NovelLibraryViewModel.Event.Failed ->
                    snackbar.showSnackbar(
                        event.message.ifBlank {
                            context.stringResource(MR.strings.novels_import_failed)
                        },
                    )
                is NovelLibraryViewModel.Event.Updated ->
                    snackbar.showSnackbar(context.stringResource(MR.strings.novels_updated, event.chapters))
            }
        }
    }

    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.label_library),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                actions = {
                    AppBarActions(
                        listOf(
                            AppBar.Action(
                                title = stringResource(MR.strings.novels_import_epub),
                                icon = MaterialSymbols.Rounded.Add,
                                iconTint = novelAccentText(),
                                onClick = importEpub,
                            ),
                            AppBar.Action(
                                title = stringResource(MR.strings.action_display),
                                icon = MaterialSymbols.Rounded.Tune,
                                onClick = { sortSheet = true },
                            ),
                            AppBar.OverflowAction(
                                title = stringResource(MR.strings.action_update_library),
                                icon = MaterialSymbols.Rounded.Refresh,
                                onClick = {
                                    viewModel.refresh()
                                    scope.launch { snackbar.showSnackbar(updatingLibrary) }
                                },
                            ),
                            AppBar.OverflowAction(
                                title = stringResource(MR.strings.action_update_category),
                                icon = MaterialSymbols.Rounded.Sync,
                                onClick = {
                                    viewModel.refreshCategory()
                                    scope.launch {
                                        snackbar.showSnackbar(
                                            if (state.categoryId != null) updatingCategory else updatingLibrary,
                                        )
                                    }
                                },
                            ),
                            AppBar.OverflowAction(
                                title = stringResource(MR.strings.action_open_random_manga),
                                icon = MaterialSymbols.Rounded.Autorenew,
                                onClick = {
                                    val id = viewModel.randomEntry()
                                    if (id != null) {
                                        appNavigator.push(Route.NovelDetail(id))
                                    } else {
                                        scope.launch { snackbar.showSnackbar(noEntries) }
                                    }
                                },
                            ),
                            AppBar.OverflowAction(
                                title = updateErrorsActionTitle(rememberUpdateErrorCount()),
                                icon = MaterialSymbols.RoundedFilled.Warning,
                                onClick = { navigator.push(UpdateErrorsScreen()) },
                            ),
                            AppBar.OverflowAction(
                                title = stringResource(MR.strings.manage_sources),
                                onClick = { appNavigator.push(Route.Sources(kind = SourceKind.NOVELS.name)) },
                            ),
                        ),
                    )
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        when {
            state.loading -> NovelGridSkeleton(Modifier.padding(padding))
            state.total == 0 -> EmptyScreen(
                message = stringResource(MR.strings.novels_empty),
                icon = MaterialSymbols.Rounded.Book,
                modifier = Modifier.padding(padding),
                actions = listOf(
                    EmptyScreenAction(MR.strings.novels_add_repo, MaterialSymbols.Rounded.Public) {
                        appNavigator.push(Route.Sources(kind = SourceKind.NOVELS.name))
                    },
                    EmptyScreenAction(MR.strings.novels_import_epub, MaterialSymbols.Rounded.Folder, importEpub),
                ),
            )
            else -> PullRefresh(
                refreshing = state.refreshing,
                onRefresh = viewModel::refresh,
                indicatorPadding = PaddingValues(top = padding.calculateTopPadding()),
            ) {
                LazyVerticalGrid(
                    columns = GridCells.Adaptive(112.dp),
                    contentPadding = PaddingValues(
                        start = GRID_PADDING,
                        end = GRID_PADDING,
                        top = padding.calculateTopPadding(),
                        bottom = padding.calculateBottomPadding() + 16.dp,
                    ),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    item(span = { GridItemSpan(maxLineSpan) }, key = "chips") {
                        FilterChips(state, viewModel)
                    }
                    if (state.items.isEmpty()) {
                        item(span = { GridItemSpan(maxLineSpan) }, key = "none") {
                            Text(
                                text = stringResource(MR.strings.novels_filter_empty),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 32.dp),
                            )
                        }
                    }
                    items(state.items, key = { "n" + it.id }) { item ->
                        val badge = NovelLibraryLogic.badge(item)
                        val badgeText = when (badge) {
                            is NovelLibraryLogic.Badge.Percent -> "${badge.value}%"
                            is NovelLibraryLogic.Badge.Chapters ->
                                stringResource(MR.strings.novels_badge_chapters, badge.read, badge.total)
                            null -> null
                        }
                        NovelPosterCell(
                            title = item.novel.title,
                            cover = remember(item.novel) { context.appGraph.novelFiles.cover(item.novel) },
                            catalog = rememberCatalogCover(item.novel.sourceId, item.novel.url, item.novel.title),
                            onClick = { appNavigator.push(Route.NovelDetail(item.id)) },
                            progress = item.progress.toFloat(),
                            badge = badgeText,
                            badgeDescription = badgeText,
                            caption = NovelPageState.storedFormat(item.novel)?.uppercase() ?: item.novel.kind.label(),
                            onLongClick = { menuFor = item },
                            pinned = item.pinnedAt > 0,
                        )
                    }
                }
            }
        }
    }

    if (sortSheet) {
        SortSheet(onDismiss = { sortSheet = false }, sort = sort, descending = descending, preferences = preferences)
    }
    menuFor?.let { item ->
        AdaptiveSheet(onDismissRequest = { menuFor = null }) {
            Column(Modifier.padding(vertical = 20.dp)) {
                Text(
                    text = item.novel.title,
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 2,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                )
                GroupedSection {
                    val pinned = item.pinnedAt > 0
                    GroupedRow(
                        title = stringResource(if (pinned) MR.strings.action_unpin else MR.strings.action_pin_to_top),
                        icon = if (pinned) MaterialSymbols.RoundedFilled.Keep else MaterialSymbols.Rounded.Keep,
                        chevron = false,
                        onClick = {
                            viewModel.togglePin(item)
                            menuFor = null
                        },
                    )
                    GroupedDivider()
                    GroupedRow(
                        title = stringResource(MR.strings.action_remove),
                        icon = MaterialSymbols.Rounded.Delete,
                        iconColor = IosColors.Red,
                        chevron = false,
                        onClick = {
                            viewModel.remove(item.id)
                            menuFor = null
                        },
                    )
                }
            }
        }
    }
}

private val GRID_PADDING = 12.dp

@Composable
private fun FilterChips(state: NovelLibraryViewModel.State, viewModel: NovelLibraryViewModel) {
    Column {
        Row(
            modifier = Modifier.scrollBleed(
                GRID_PADDING,
            ).horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            NovelLibraryFilter.entries.forEach { filter ->
                FilterPill(
                    selected = filter in state.filters,
                    onClick = { viewModel.toggleFilter(filter) },
                    label = { Text(filter.label()) },
                )
            }
        }
        if (state.categories.isNotEmpty()) {
            Row(
                modifier = Modifier.scrollBleed(
                    GRID_PADDING,
                ).horizontalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                FilterPill(
                    selected = state.categoryId == null,
                    onClick = { viewModel.selectCategory(null) },
                    label = { Text(stringResource(MR.strings.all)) },
                )
                state.categories.forEach { category ->
                    FilterPill(
                        selected = state.categoryId == category.id,
                        onClick = { viewModel.selectCategory(category.id) },
                        label = { Text(category.name) },
                    )
                }
            }
        }
    }
}

@Composable
private fun SortSheet(
    onDismiss: () -> Unit,
    sort: NovelLibrarySort,
    descending: Boolean,
    preferences: mihon.feature.novels.NovelPreferences,
) {
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(vertical = 20.dp)) {
            GroupedSection(header = stringResource(MR.strings.action_sort)) {
                NovelLibrarySort.entries.forEachIndexed { index, option ->
                    if (index > 0) GroupedDivider()
                    GroupedRow(
                        title = option.label(),
                        chevron = false,
                        trailing = {
                            if (option == sort) Icon(MaterialSymbols.Rounded.Check, null, tint = novelAccentText())
                        },
                        onClick = { preferences.librarySort.set(option) },
                    )
                }
                GroupedDivider()
                GroupedSwitchRow(
                    title = stringResource(MR.strings.novels_sort_reverse),
                    checked = descending,
                    onCheckedChange = preferences.librarySortDescending::set,
                )
            }
        }
    }
}

@Composable
fun NovelLibraryFilter.label(): String = stringResource(
    when (this) {
        NovelLibraryFilter.WEB -> MR.strings.novels_kind_web
        NovelLibraryFilter.LIGHT -> MR.strings.novels_kind_light
        NovelLibraryFilter.BOOK -> MR.strings.novels_kind_book
        NovelLibraryFilter.DOWNLOADED -> MR.strings.novels_filter_downloaded
        NovelLibraryFilter.UNREAD -> MR.strings.novels_filter_unread
    },
)

@Composable
private fun NovelLibrarySort.label(): String = stringResource(
    when (this) {
        NovelLibrarySort.TITLE -> MR.strings.novels_sort_title
        NovelLibrarySort.LAST_READ -> MR.strings.novels_sort_last_read
        NovelLibrarySort.DATE_ADDED -> MR.strings.novels_sort_date_added
        NovelLibrarySort.UNREAD -> MR.strings.novels_sort_unread
    },
)

@Composable
fun NovelGridSkeleton(modifier: Modifier = Modifier, browse: Boolean = false) {
    LazyVerticalGrid(
        columns = GridCells.Adaptive(112.dp),
        // Browse grids use the manga source grid's 8 dp margin.
        contentPadding = PaddingValues(if (browse) 8.dp else 12.dp),
        modifier = modifier.fillMaxWidth(),
        userScrollEnabled = false,
    ) {
        items(12) { NovelSkeletonCell() }
    }
}
