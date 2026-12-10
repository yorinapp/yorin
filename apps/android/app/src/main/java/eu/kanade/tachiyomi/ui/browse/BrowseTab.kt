package eu.kanade.tachiyomi.ui.browse

import androidx.compose.animation.graphics.res.animatedVectorResource
import androidx.compose.animation.graphics.vector.AnimatedImageVector
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import cafe.adriel.voyager.navigator.tab.LocalTabNavigator
import cafe.adriel.voyager.navigator.tab.TabOptions
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.TabbedScreen
import eu.kanade.presentation.util.Tab
import eu.kanade.presentation.util.rememberAnimatedVectorPainter
import eu.kanade.tachiyomi.R
import eu.kanade.tachiyomi.ui.browse.extension.ExtensionsViewModel
import eu.kanade.tachiyomi.ui.browse.extension.extensionsTab
import eu.kanade.tachiyomi.ui.browse.migration.sources.migrateSourceTab
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen
import eu.kanade.tachiyomi.ui.browse.source.sourcesTab
import eu.kanade.tachiyomi.ui.main.MainActivity
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.receiveAsFlow
import mihon.feature.browse.modern.BrowseStyleDialog
import mihon.feature.browse.modern.CustomizeBrowseSheet
import mihon.feature.browse.modern.ModernMangaBrowse
import mihon.feature.browse.modern.StyledBrowse
import mihon.feature.browse.modern.browseOptions
import mihon.feature.managesources.ExtensionsScreen
import mihon.feature.managesources.ExtensionsTab
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaTabHost
import mihon.feature.media.ui.browse.MediaBrowseScreen
import mihon.feature.novels.ui.NovelBrowseScreen
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Explore
import mihon.icons.materialsymbols.roundedfilled.Extension
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

data object BrowseTab : Tab {

    override val options: TabOptions
        @Composable
        get() {
            return TabOptions(
                index = 2u,
                title = stringResource(MR.strings.browse),
                icon = rememberVectorPainter(MaterialSymbols.RoundedFilled.Explore),
            )
        }

    override suspend fun onReselect(navigator: Navigator) {
        navigator.push(GlobalSearchScreen())
    }

    private val switchToExtensionTabChannel = Channel<String?>(1, BufferOverflow.DROP_OLDEST)

    /** Shows the extensions tab, searched for [query] when given. */
    fun showExtension(query: String? = null) {
        switchToExtensionTabChannel.trySend(query)
    }

    @Composable
    override fun Content() {
        MediaTabHost(
            manga = { MangaContent() },
            media = { if (it == MediaMode.NOVELS) NovelBrowseScreen() else MediaBrowseScreen(it) },
        )
    }

    @Composable
    private fun MangaContent() {
        StyledBrowse(traditional = { TraditionalMangaContent() }, modern = { ModernMangaBrowse() })
        val context = LocalContext.current
        LaunchedEffect(Unit) {
            (context as? MainActivity)?.ready = true
            // Sources come from the extensions, which wait for the first screen otherwise
            mihon.app.LaunchGate.demand()
        }
    }

    /** Also the TV's manga Browse (sources, extensions, migrate). */
    @Composable
    internal fun TraditionalMangaContent() {
        var picking by rememberSaveable { mutableStateOf(false) }
        var customizing by rememberSaveable { mutableStateOf(false) }
        val navigator = LocalNavigator.currentOrThrow
        val options = listOf<AppBar.AppBarAction>(
            AppBar.Action(
                title = stringResource(MR.strings.label_extensions),
                icon = MaterialSymbols.RoundedFilled.Extension,
                onClick = { navigator.push(SourcesScreen(SourceKind.MANGA)) },
            ),
        ) + browseOptions(MediaMode.MANGA, onStyle = { picking = true }, onCustomize = { customizing = true })

        // Hoisted for extensions tab's search bar
        val extensionsViewModel = metroViewModel<ExtensionsViewModel>()
        val extensionsSearchQuery by extensionsViewModel.searchQuery.collectAsStateWithLifecycle()

        val tabs = listOf(
            sourcesTab(),
            extensionsTab(extensionsViewModel),
            migrateSourceTab(),
        ).map { it.copy(actions = it.actions + options) }

        val state = rememberPagerState { tabs.size }

        TabbedScreen(
            titleRes = MR.strings.browse,
            tabs = tabs,
            state = state,
            searchQuery = extensionsSearchQuery,
            onChangeSearchQuery = extensionsViewModel::search,
        )
        LaunchedEffect(Unit) {
            switchToExtensionTabChannel.receiveAsFlow()
                .collectLatest { query ->
                    if (query != null) extensionsViewModel.search(query)
                    state.scrollToPage(1)
                }
        }

        if (picking) BrowseStyleDialog(onDismissRequest = { picking = false })
        if (customizing) CustomizeBrowseSheet(MediaMode.MANGA, onDismissRequest = { customizing = false })
    }
}
