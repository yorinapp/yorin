package mihon.feature.novels.ui

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.tachiyomi.ui.main.MainActivity
import mihon.app.di.appGraph
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.browse.DiscoverSourcesPicker
import mihon.feature.sources.browse.BrowseSourcesBody
import mihon.feature.sources.browse.browseSourcesOverflow
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.roundedfilled.Extension
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState

/** The Browse tab in Novels mode: the installed plugins, each opening its Popular, Latest and Search. */
@Composable
fun NovelBrowseScreen() {
    val navigator = LocalNavigator.currentOrThrow
    val context = LocalContext.current
    val viewModel = metroViewModel<NovelSourcesViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val servers = metroViewModel<OpdsServersViewModel>()
    val discover = metroViewModel<NovelDiscoverViewModel>()
    val rows by discover.state.collectAsStateWithLifecycle()
    val copies = metroViewModel<FindCopyViewModel>()
    val copyState by copies.state.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { discover.load() }
    LaunchedEffect(Unit) { (context as? MainActivity)?.ready = true }
    LifecycleResumeEffect(Unit) {
        viewModel.reload()
        onPauseOrDispose {}
    }
    val discoverPreferences = context.appGraph.discoverPreferences
    val segment by discoverPreferences.browseSegment.collectAsState()

    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.browse),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                actions = { AppBarActions(browseSourcesOverflow(showAdd = segment == 1)) },
                bottomContent = { DiscoverSourcesPicker(segment, discoverPreferences.browseSegment::set) },
            )
        },
    ) { padding ->
        if (segment == 1) {
            BrowseSourcesBody(MediaMode.NOVELS, padding)
        } else if (!state.loaded) {
            LoadingScreen(Modifier.padding(padding))
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(
                    top = padding.calculateTopPadding() + 8.dp,
                    bottom = padding.calculateBottomPadding() + 24.dp,
                ),
            ) {
                item {
                    BookRowSection(
                        stringResource(MR.strings.novels_discover_light_novels),
                        rows.lightNovels,
                        copies::show,
                    )
                }
                item {
                    BookRowSection(
                        stringResource(MR.strings.novels_discover_trending_books),
                        rows.trending,
                        copies::show,
                    )
                }
                item {
                    GutenbergRow(
                        rows.gutenberg,
                        onOpen = { navigator.push(GutenbergScreen(it)) },
                    )
                }
                item { NovelServersSection(servers) }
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
