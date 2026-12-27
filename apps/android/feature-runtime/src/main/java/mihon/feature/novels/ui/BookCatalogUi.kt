package mihon.feature.novels.ui

import android.util.LruCache
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.media.jellyfin.ui.SheetButton
import mihon.feature.novels.opds.BookCard
import mihon.feature.novels.opds.Gutenberg
import mihon.feature.novels.opds.Opds
import mihon.feature.novels.opds.OpdsException
import mihon.feature.novels.opds.OpdsPublication
import mihon.feature.sources.RemoveServerRow
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Edit
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Refresh
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/** A message for a failed catalog call, in the words the screens show. */
@Composable
fun catalogErrorMessage(error: Throwable): String = when (error) {
    is OpdsException.Unauthorized -> stringResource(MR.strings.novels_catalog_error_auth, error.host)
    is OpdsException.Offline -> stringResource(MR.strings.novels_catalog_error_offline, error.host)
    is OpdsException.NotAFeed -> stringResource(MR.strings.novels_catalog_error_not_catalog)
    is OpdsException.NotFound -> stringResource(MR.strings.novels_catalog_error_not_found, error.host)
    is OpdsException.Http -> stringResource(MR.strings.novels_catalog_error_http, error.host, error.status)
    is OpdsException.TooLarge -> stringResource(MR.strings.novels_catalog_error_too_large)
    is OpdsException.Invalid -> error.message?.takeIf { it.isNotBlank() }
        ?: stringResource(MR.strings.novels_catalog_error_generic)
    is IllegalStateException -> stringResource(MR.strings.novels_catalog_error_removed)
    else -> stringResource(MR.strings.novels_catalog_error_generic)
}

/** Covers of a server that wants a login, kept for the session. */
private object LoginCovers {
    val cache = LruCache<String, ByteArray>(24)
}

/** A cover loaded by the image loader, or through the server's login when [needsLogin] (its own origin only). */
@Composable
private fun rememberCover(
    url: String?,
    needsLogin: (String) -> Boolean,
    load: suspend (String) -> ByteArray?,
): Any? {
    url ?: return null
    if (!needsLogin(url)) return url
    val bytes by produceState<ByteArray?>(LoginCovers.cache[url], url) {
        if (value == null) {
            value = withContext(Dispatchers.IO) { load(url) }?.also { LoginCovers.cache.put(url, it) }
        }
    }
    return bytes
}

@Composable
private fun CatalogError(
    error: Throwable,
    onRetry: () -> Unit,
    onEditServer: (() -> Unit)?,
    footer: (@Composable () -> Unit)? = null,
) {
    val auth = error is OpdsException.Unauthorized
    EmptyScreen(
        message = catalogErrorMessage(error),
        icon = MaterialSymbols.Rounded.Error,
        actions = listOfNotNull(
            if (auth && onEditServer != null) {
                EmptyScreenAction(MR.strings.novels_edit_server, MaterialSymbols.Rounded.Edit, onEditServer)
            } else {
                null
            },
            EmptyScreenAction(MR.strings.action_retry, MaterialSymbols.Rounded.Refresh, onRetry),
        ),
        footer = footer,
    )
}

/** One catalog book's page: cover, title, authors, summary, and Add to library (or Open when it is in). */
@Composable
private fun BookSheet(
    card: BookCard?,
    title: String,
    loading: Boolean,
    problem: Throwable?,
    add: BookAddState,
    cover: Any?,
    onAdd: () -> Unit,
    onOpen: (Long) -> Unit,
    onDismiss: () -> Unit,
) {
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                NovelCover(cover, card?.title ?: title, Modifier.width(96.dp))
                Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.weight(1f)) {
                    Text(card?.title ?: title, style = MaterialTheme.typography.titleMedium)
                    card?.authors?.takeIf { it.isNotEmpty() }?.let {
                        Text(
                            it.joinToString(", "),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    val facts = listOfNotNull(card?.format?.name, card?.language?.uppercase()).joinToString(" · ")
                    if (facts.isNotEmpty()) {
                        Text(facts, style = MaterialTheme.typography.labelMedium, color = novelAccentText())
                    }
                }
            }
            card?.summary?.let { Text(it, style = MaterialTheme.typography.bodyMedium) }
            if (loading) {
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(Modifier.heightIn(max = 28.dp), strokeWidth = 2.dp)
                }
            }
            val failure = add.error ?: problem
            failure?.let {
                Text(
                    catalogErrorMessage(it),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            if (card != null && card.format == null && !loading) {
                Text(
                    stringResource(MR.strings.novels_catalog_error_no_format),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            val novelId = add.novelId
            if (novelId != null) {
                Text(
                    stringResource(MR.strings.novels_in_library),
                    style = MaterialTheme.typography.labelMedium,
                    color = novelAccentText(),
                )
                SheetButton(stringResource(MR.strings.novels_book_open), enabled = true, busy = false) {
                    onOpen(novelId)
                }
            } else {
                SheetButton(
                    text = stringResource(
                        if (add.adding) MR.strings.novels_book_adding else MR.strings.novels_add_to_library,
                    ),
                    enabled = !add.adding && !loading && card?.format != null,
                    busy = add.adding,
                    onClick = onAdd,
                )
            }
        }
    }
}

private fun OpdsPublication.card(): BookCard = BookCard(
    key = key,
    title = title,
    authors = authors,
    summary = summary,
    language = language,
    cover = cover ?: thumbnail,
    format = Opds.pickAcquisition(acquisitions)?.second,
    publication = this,
)

/** A page of an OPDS server's catalog; a link in it opens the next page, a book opens its sheet. */
class OpdsCatalogScreen(
    private val serverId: Long,
    private val url: String = "",
    private val title: String = "",
) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val viewModel = assistedMetroViewModel<OpdsCatalogViewModel, OpdsCatalogViewModel.Factory> {
            create(serverId, url)
        }
        val servers = metroViewModel<OpdsServersViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val snackbar = remember { SnackbarHostState() }
        val grid = rememberLazyGridState()
        var editing by rememberSaveable { mutableStateOf(false) }
        val context = LocalContext.current
        val noSearch = stringResource(MR.strings.novels_catalog_no_search)
        val removeRow: (@Composable () -> Unit)? = if (url.isBlank() && viewModel.server != null) {
            {
                RemoveServerRow(
                    name = viewModel.server!!.name,
                    message = stringResource(MR.strings.novels_server_remove_message),
                    onRemove = {
                        servers.remove(serverId)
                        navigator.pop()
                    },
                )
            }
        } else {
            null
        }

        LaunchedEffect(Unit) {
            viewModel.events.collect { event ->
                when (event) {
                    is OpdsCatalogViewModel.Event.OpenSearch ->
                        navigator.push(OpdsCatalogScreen(serverId, event.url, event.terms))
                    is OpdsCatalogViewModel.Event.Failed -> snackbar.showSnackbar(
                        context.catalogErrorText(event.error),
                    )
                    OpdsCatalogViewModel.Event.NoSearch -> snackbar.showSnackbar(noSearch)
                }
            }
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
                    title = title.ifBlank { state.title.ifBlank { viewModel.server?.name.orEmpty() } },
                    navigateUp = navigator::pop,
                )
            },
            snackbarHost = { SnackbarHost(snackbar) },
        ) { padding ->
            Box(Modifier.padding(top = padding.calculateTopPadding())) {
                when {
                    state.loading -> NovelGridSkeleton()
                    state.error != null -> CatalogError(
                        state.error!!,
                        onRetry = viewModel::reload,
                        onEditServer = { editing = true },
                        footer = removeRow,
                    )
                    state.navigation.isEmpty() && state.groups.isEmpty() && state.items.isEmpty() -> EmptyScreen(
                        message = stringResource(MR.strings.novels_catalog_empty),
                        icon = MaterialSymbols.Rounded.Book,
                        footer = removeRow,
                    )
                    else -> LazyVerticalGrid(
                        state = grid,
                        columns = GridCells.Adaptive(112.dp),
                        contentPadding = PaddingValues(
                            start = 12.dp,
                            end = 12.dp,
                            bottom =
                            padding.calculateBottomPadding() + 16.dp,
                        ),
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        if (state.searchable) {
                            item(span = { GridItemSpan(maxLineSpan) }, key = "search") {
                                var text by rememberSaveable { mutableStateOf("") }
                                IosSearchField(
                                    query = text,
                                    onQueryChange = { text = it },
                                    placeholder = stringResource(MR.strings.novels_catalog_search_placeholder),
                                    onSearch = viewModel::search,
                                    modifier = Modifier.padding(bottom = 8.dp),
                                )
                            }
                        }
                        if (state.navigation.isNotEmpty()) {
                            item(span = { GridItemSpan(maxLineSpan) }, key = "navigation") {
                                GroupedSection {
                                    state.navigation.forEachIndexed { index, link ->
                                        if (index > 0) GroupedDivider()
                                        GroupedRow(
                                            title = link.title,
                                            subtitle = link.summary,
                                            onClick = {
                                                navigator.push(OpdsCatalogScreen(serverId, link.href, link.title))
                                            },
                                        )
                                    }
                                }
                            }
                        }
                        state.groups.forEachIndexed { index, group ->
                            item(span = { GridItemSpan(maxLineSpan) }, key = "group-header-$index") {
                                GroupedSectionHeader(
                                    title = group.title,
                                    modifier = Modifier.padding(top = 12.dp),
                                    trailing = group.href?.let { more ->
                                        {
                                            Text(
                                                stringResource(MR.strings.novels_catalog_more),
                                                color = novelAccentText(),
                                                style = MaterialTheme.typography.labelLarge,
                                                modifier = Modifier
                                                    .heightIn(min = 48.dp)
                                                    .clickable(role = Role.Button) {
                                                        navigator.push(OpdsCatalogScreen(serverId, more, group.title))
                                                    }
                                                    .padding(horizontal = 8.dp),
                                            )
                                        }
                                    },
                                )
                            }
                            group.navigation.forEach { link ->
                                item(span = { GridItemSpan(maxLineSpan) }, key = "group-$index-nav-${link.href}") {
                                    GroupedSection {
                                        GroupedRow(
                                            title = link.title,
                                            onClick = {
                                                navigator.push(OpdsCatalogScreen(serverId, link.href, link.title))
                                            },
                                        )
                                    }
                                }
                            }
                            publicationCells(group.publications, "group-$index", viewModel)
                        }
                        publicationCells(state.items, "item", viewModel)
                        if (state.loadingMore) loadingMoreItem()
                        removeRow?.let { row ->
                            item(span = { GridItemSpan(maxLineSpan) }, key = "remove") { row() }
                        }
                    }
                }
            }
        }

        state.selected?.let { publication ->
            val cover =
                rememberCover(publication.cover ?: publication.thumbnail, viewModel::needsLogin, viewModel::image)
            BookSheet(
                card = publication.card(),
                title = publication.title,
                loading = false,
                problem = null,
                add = state.add,
                cover = cover,
                onAdd = viewModel::add,
                onOpen = { id ->
                    viewModel.select(null)
                    appNavigator.push(Route.NovelDetail(id))
                },
                onDismiss = { viewModel.select(null) },
            )
        }
        if (editing) {
            viewModel.server?.let { record ->
                AddOpdsServerSheet(
                    server = record,
                    viewModel = servers,
                    onDismiss = { editing = false },
                    onSaved = {
                        editing = false
                        viewModel.reload()
                    },
                )
            }
        }
    }

    private fun LazyGridScope.publicationCells(
        list: List<OpdsPublication>,
        prefix: String,
        viewModel: OpdsCatalogViewModel,
    ) {
        items(list, key = { "$prefix-${it.key}" }) { publication ->
            val cover =
                rememberCover(publication.thumbnail ?: publication.cover, viewModel::needsLogin, viewModel::image)
            NovelPosterCell(
                title = publication.title,
                cover = cover,
                caption = publication.authors.firstOrNull(),
                badge = Opds.pickAcquisition(publication.acquisitions)?.second?.name,
                onClick = { viewModel.select(publication) },
            )
        }
    }
}

/**
 * Project Gutenberg: Popular or search; a book opens its sheet, which reads the book's own page first. With [open]
 * (a book from Discover) its sheet is open at once.
 */
class GutenbergScreen(private val open: Gutenberg.Entry? = null) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val viewModel = metroViewModel<GutenbergViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val snackbar = remember { SnackbarHostState() }
        val grid = rememberLazyGridState()
        val context = LocalContext.current

        LaunchedEffect(Unit) {
            viewModel.failures.collect { snackbar.showSnackbar(context.catalogErrorText(it)) }
        }
        LaunchedEffect(open) { open?.let(viewModel::select) }
        LaunchedEffect(grid) {
            snapshotFlow {
                val last = grid.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
                last >= grid.layoutInfo.totalItemsCount - 6
            }.collect { nearEnd -> if (nearEnd) viewModel.loadMore() }
        }

        Scaffold(
            topBar = {
                AppBar(title = stringResource(MR.strings.novels_server_gutenberg), navigateUp = navigator::pop)
            },
            snackbarHost = { SnackbarHost(snackbar) },
        ) { padding ->
            Column(Modifier.padding(top = padding.calculateTopPadding())) {
                SegmentedPicker(
                    options = listOf(
                        stringResource(MR.strings.novels_popular),
                        stringResource(MR.strings.action_search),
                    ),
                    selectedIndex = if (state.searching) 1 else 0,
                    onSelect = { if (it == 1) viewModel.showSearch() else viewModel.showPopular() },
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                )
                if (state.searching) {
                    var text by rememberSaveable { mutableStateOf(state.query) }
                    IosSearchField(
                        query = text,
                        onQueryChange = { text = it },
                        placeholder = stringResource(MR.strings.novels_gutenberg_search_placeholder),
                        onSearch = viewModel::search,
                    )
                }
                when {
                    state.loading -> NovelGridSkeleton()
                    state.error != null -> CatalogError(state.error!!, onRetry = viewModel::reload, onEditServer = null)
                    state.items.isEmpty() -> EmptyScreen(
                        message = stringResource(
                            if (state.searching && state.query.isBlank()) {
                                MR.strings.novels_search_hint
                            } else {
                                MR.strings.novels_no_results
                            },
                        ),
                        icon = MaterialSymbols.Rounded.Book,
                    )
                    else -> LazyVerticalGrid(
                        state = grid,
                        columns = GridCells.Adaptive(112.dp),
                        contentPadding = PaddingValues(
                            start = 12.dp,
                            end = 12.dp,
                            bottom =
                            padding.calculateBottomPadding() + 16.dp,
                        ),
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        items(state.items, key = { it.number }) { entry ->
                            NovelPosterCell(
                                title = entry.title,
                                cover = Gutenberg.thumbnailUrl(entry.number),
                                caption = entry.author,
                                onClick = { viewModel.select(entry) },
                            )
                        }
                        if (state.loadingMore) loadingMoreItem()
                    }
                }
            }
        }

        state.selected?.let { entry ->
            BookSheet(
                card = state.detail ?: BookCard(
                    key = entry.number.toString(),
                    title = entry.title,
                    authors = listOfNotNull(entry.author),
                    cover = Gutenberg.coverUrl(entry.number),
                ),
                title = entry.title,
                loading = state.detail == null && state.detailError == null,
                problem = state.detailError,
                add = state.add,
                cover = Gutenberg.coverUrl(entry.number),
                onAdd = viewModel::add,
                onOpen = { id ->
                    viewModel.select(null)
                    appNavigator.push(Route.NovelDetail(id))
                },
                onDismiss = { viewModel.select(null) },
            )
        }
    }
}

private fun LazyGridScope.loadingMoreItem() {
    item(span = { GridItemSpan(maxLineSpan) }) {
        Row(Modifier.fillMaxWidth().padding(16.dp), horizontalArrangement = Arrangement.Center) {
            CircularProgressIndicator(Modifier.heightIn(max = 28.dp), strokeWidth = 2.dp)
        }
    }
}

private fun android.content.Context.catalogErrorText(error: Throwable): String = when (error) {
    is OpdsException.Unauthorized -> stringResource(MR.strings.novels_catalog_error_auth, error.host)
    is OpdsException.Offline -> stringResource(MR.strings.novels_catalog_error_offline, error.host)
    is OpdsException.NotAFeed -> stringResource(MR.strings.novels_catalog_error_not_catalog)
    is OpdsException.NotFound -> stringResource(MR.strings.novels_catalog_error_not_found, error.host)
    is OpdsException.Http -> stringResource(MR.strings.novels_catalog_error_http, error.host, error.status)
    else -> stringResource(MR.strings.novels_catalog_error_generic)
}
