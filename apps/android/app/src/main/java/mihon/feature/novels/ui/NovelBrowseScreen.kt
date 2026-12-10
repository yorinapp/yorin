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
import mihon.feature.managesources.ExtensionsScreen
import mihon.feature.managesources.ExtensionsTab
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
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
    val hiddenIds by context.appGraph.novelPreferences.hiddenSources.collectAsState()
    val shownPlugins = state.installed.filter { it.sourceId.toString() !in hiddenIds }
    val manage = { navigator.push(SourcesScreen(SourceKind.NOVELS)) }

    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.browse),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                actions = {
                    AppBarActions(
                        listOf(
                            AppBar.Action(
                                title = stringResource(MR.strings.label_extensions),
                                icon = MaterialSymbols.RoundedFilled.Extension,
                                iconTint = novelAccentText(),
                                onClick = manage,
                            ),
                        ),
                    )
                },
            )
        },
    ) { padding ->
        if (!state.loaded) {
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
                item {
                    GroupedSection(header = stringResource(MR.strings.novels_sources)) {
                        if (shownPlugins.isEmpty() && state.broken.isEmpty()) {
                            GroupedRow(
                                title = stringResource(MR.strings.novels_add_repo),
                                subtitle = stringResource(MR.strings.novels_no_sources),
                                icon = MaterialSymbols.Rounded.Public,
                                iconColor = novelAccentText(),
                                onClick = manage,
                            )
                        }
                        shownPlugins.forEachIndexed { index, plugin ->
                            if (index > 0) GroupedDivider()
                            GroupedRow(
                                title = plugin.name,
                                subtitle = listOf(plugin.lang, plugin.version).filter {
                                    it.isNotBlank()
                                }.joinToString(" · "),
                                icon = MaterialSymbols.Rounded.Book,
                                iconColor = novelAccentText(),
                                onClick = { navigator.push(NovelSourceScreen(plugin.sourceId)) },
                            )
                        }
                        state.broken.forEach { plugin ->
                            if (shownPlugins.isNotEmpty() || plugin != state.broken.first()) GroupedDivider()
                            GroupedRow(
                                title = plugin.name,
                                subtitle = stringResource(MR.strings.novels_plugin_broken),
                                icon = MaterialSymbols.Rounded.Public,
                                iconColor = IosColors.Red,
                                onClick = manage,
                            )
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
