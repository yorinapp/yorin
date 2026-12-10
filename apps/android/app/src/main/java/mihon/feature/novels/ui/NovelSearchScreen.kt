package mihon.feature.novels.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.ui.search.SearchScopeChips
import mihon.feature.media.ui.search.SearchScopeState
import mihon.feature.novels.NovelPluginImage
import mihon.feature.novels.runtime.InstalledNovelPlugin
import mihon.feature.novels.runtime.NovelRuntimeException
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.theme.GroupedSectionHeader

/** The Search tab with the Novels scope: library matches, then each installed plugin's results. */
@Composable
fun NovelSearchScreen(scope: SearchScopeState) {
    val navigator = LocalNavigator.currentOrThrow
    val context = LocalContext.current
    val viewModel = metroViewModel<NovelSearchViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val coroutines = rememberCoroutineScope()
    val copies = metroViewModel<FindCopyViewModel>()
    val copyState by copies.state.collectAsStateWithLifecycle()
    var pendingCheck by remember { mutableStateOf<Pair<InstalledNovelPlugin, String>?>(null) }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        pendingCheck?.let { (plugin, host) ->
            pendingCheck = null
            viewModel.confirmed(plugin, host, context.webViewUserAgent())
        }
    }
    LaunchedEffect(scope.query, scope.submitted) { if (scope.query.isNotBlank()) viewModel.search(scope.query) }

    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.action_search),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                bottomContent = {
                    IosSearchField(
                        query = scope.query,
                        onQueryChange = { scope.query = it },
                        placeholder = stringResource(MR.strings.novels_search_placeholder),
                        onSearch = viewModel::search,
                    )
                },
            )
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(top = padding.calculateTopPadding(), bottom = 24.dp),
        ) {
            item { SearchScopeChips(scope, Modifier.padding(bottom = 8.dp)) }
            when {
                state.query.isEmpty() -> item {
                    EmptyScreen(
                        message = stringResource(MR.strings.novels_search_hint),
                        icon = MaterialSymbols.Rounded.Search,
                        // A list item has no height bound, and EmptyScreen scrolls: it needs one.
                        modifier = Modifier.fillParentMaxHeight(0.6f),
                    )
                }
                else -> {
                    if (state.library.isNotEmpty()) {
                        item { GroupedSectionHeader(stringResource(MR.strings.search_section_library)) }
                        item {
                            LazyRow(
                                contentPadding = PaddingValues(horizontal = 12.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                items(state.library, key = { it.id }) { novel ->
                                    NovelPosterCell(
                                        title = novel.title,
                                        cover = context.appGraph.novelFiles.cover(novel),
                                        catalog = rememberCatalogCover(novel.sourceId, novel.url, novel.title),
                                        onClick = { navigator.push(NovelDetailScreen(novel.id)) },
                                        modifier = Modifier.width(112.dp),
                                    )
                                }
                            }
                        }
                    }
                    item(key = "books") {
                        val books = state.books
                        val found = books.results
                        when {
                            books.loading -> {
                                GroupedSectionHeader(stringResource(MR.strings.novels_search_books))
                                CircularProgressIndicator(Modifier.padding(20.dp), strokeWidth = 2.dp)
                            }
                            found != null && found.books.isNotEmpty() -> {
                                BookRowSection(
                                    stringResource(MR.strings.novels_search_books),
                                    DiscoverRow(found.books, loading = false),
                                    copies::show,
                                )
                                if (found.failed.isNotEmpty()) {
                                    Text(
                                        stringResource(
                                            MR.strings.novels_books_not_answered,
                                            found.failed.joinToString(),
                                        ),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
                                    )
                                }
                            }
                        }
                    }
                    if (state.noSources) {
                        item {
                            Text(
                                stringResource(MR.strings.novels_no_sources),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(20.dp),
                            )
                        }
                    }
                    NovelSearchOrder.order(state.sources, { it.kind }, { it.arrived }).forEach { result ->
                        val name = result.plugin.name
                        val key = result.plugin.pluginId
                        when (result.kind) {
                            SearchRowKind.EMPTY -> item(key = "r$key") {
                                Text(
                                    "$name · " + stringResource(MR.strings.novels_no_results),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                                )
                            }
                            SearchRowKind.LOADING -> {
                                item(key = "h$key") { GroupedSectionHeader(name) }
                                item(key = "r$key") {
                                    CircularProgressIndicator(Modifier.padding(20.dp), strokeWidth = 2.dp)
                                }
                            }
                            SearchRowKind.CHECK -> {
                                item(key = "h$key") { GroupedSectionHeader(name) }
                                item(key = "r$key") {
                                    // A check never opens by itself during a search: the user taps to confirm it.
                                    Column {
                                        Text(
                                            stringResource(MR.strings.novels_needs_check),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                                        )
                                        val challenge = result.error as? NovelRuntimeException.Challenge
                                        val url = (challenge?.url ?: result.plugin.site).orEmpty()
                                        if (url.isNotBlank()) {
                                            TextButton(
                                                onClick = {
                                                    val host = runCatching {
                                                        java.net.URI(url).host
                                                    }.getOrNull().orEmpty()
                                                    pendingCheck = result.plugin to host
                                                    navigator.push(WebViewScreen(url, host))
                                                },
                                                modifier = Modifier.padding(horizontal = 12.dp).heightIn(min = 48.dp),
                                            ) {
                                                Text(stringResource(MR.strings.novels_confirm_in_browser))
                                            }
                                        }
                                    }
                                }
                            }
                            SearchRowKind.FAILED -> item(key = "r$key") {
                                Row(
                                    Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Text(
                                        stringResource(
                                            MR.strings.novels_search_failed,
                                            name,
                                            result.error?.message.orEmpty(),
                                        ),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.error,
                                        modifier = Modifier.weight(1f),
                                    )
                                    TextButton(onClick = { viewModel.confirmed(result.plugin, null, null) }) {
                                        Text(stringResource(MR.strings.action_retry))
                                    }
                                }
                            }
                            SearchRowKind.RESULTS -> {
                                item(key = "h$key") { GroupedSectionHeader(name) }
                                item(key = "r$key") {
                                    LazyRow(
                                        contentPadding = PaddingValues(horizontal = 12.dp),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        items(result.items, key = { it.path }) { item ->
                                            NovelPosterCell(
                                                title = item.name,
                                                cover = NovelPluginImage.of(item.cover),
                                                catalog = rememberCatalogCover(
                                                    result.plugin.sourceId,
                                                    item.path,
                                                    item.name,
                                                ),
                                                onClick = {
                                                    coroutines.launch {
                                                        runCatching { viewModel.open(result.plugin.sourceId, item) }
                                                            .onSuccess { navigator.push(NovelDetailScreen(it)) }
                                                    }
                                                },
                                                modifier = Modifier.width(112.dp),
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    BookMetadataSheet(
        state = copyState,
        onFind = copies::find,
        onAdd = copies::add,
        onOpen = { id ->
            copies.dismiss()
            navigator.push(NovelDetailScreen(id))
        },
        onDismiss = copies::dismiss,
        onRetry = copies::retry,
        siteOf = copies::siteOf,
        onCheckPassed = copies::checkPassed,
    )
}
