package eu.kanade.tachiyomi.ui.browse

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import cafe.adriel.voyager.navigator.tab.TabOptions
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.presentation.util.Tab
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen
import eu.kanade.tachiyomi.ui.main.LaunchReadyHost
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.receiveAsFlow
import mihon.feature.browse.modern.BrowseStyleDialog
import mihon.feature.browse.modern.CustomizeBrowseSheet
import mihon.feature.browse.modern.ModernMangaBrowse
import mihon.feature.browse.modern.StyledBrowse
import mihon.feature.browse.modern.browseOptions
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaTabHost
import mihon.feature.media.ui.browse.MediaBrowseScreen
import mihon.feature.novels.ui.NovelBrowseScreen
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import mihon.feature.sources.browse.BrowseSourcesBody
import mihon.feature.sources.browse.browseSourcesOverflow
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.TravelExplore
import mihon.icons.materialsymbols.roundedfilled.Explore
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.Scaffold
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

    /** Opens Settings › Sources, searched for [query] when given. */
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
        StyledBrowse(
            traditional = { TraditionalMangaContent() },
            modern = {
                ExtensionRequests()
                ModernMangaBrowse()
            },
        )
        val context = LocalContext.current
        LaunchedEffect(Unit) {
            (context as? LaunchReadyHost)?.ready = true
            // Sources come from the extensions, which wait for the first screen otherwise
            mihon.app.LaunchGate.demand()
        }
    }

    /** The manga sources, then what the repositories offer. */
    @Composable
    private fun TraditionalMangaContent() {
        var picking by rememberSaveable { mutableStateOf(false) }
        var customizing by rememberSaveable { mutableStateOf(false) }
        val navigator = LocalNavigator.currentOrThrow
        ExtensionRequests()
        Scaffold(
            topBarScrollBehavior = tabRootScrollBehavior(),
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.browse),
                    largeTitle = true,
                    scrollBehavior = scrollBehavior,
                    actions = {
                        AppBarActions(
                            listOf<AppBar.AppBarAction>(
                                AppBar.Action(
                                    title = stringResource(MR.strings.action_global_search),
                                    icon = MaterialSymbols.Rounded.TravelExplore,
                                    onClick = { navigator.push(GlobalSearchScreen()) },
                                ),
                            ) + browseOptions(MediaMode.MANGA, onStyle = { picking = true }, onCustomize = {
                                customizing = true
                            }) + browseSourcesOverflow(),
                        )
                    },
                )
            },
        ) { padding -> BrowseSourcesBody(MediaMode.MANGA, padding) }
        if (picking) BrowseStyleDialog(onDismissRequest = { picking = false })
        if (customizing) CustomizeBrowseSheet(MediaMode.MANGA, onDismissRequest = { customizing = false })
    }

    /** "Find an extension for this source": opens Settings › Sources searched for the name. */
    @Composable
    internal fun ExtensionRequests() {
        val navigator = LocalNavigator.currentOrThrow
        LaunchedEffect(Unit) {
            switchToExtensionTabChannel.receiveAsFlow().collectLatest { query ->
                navigator.push(SourcesScreen(SourceKind.MANGA, query = query.orEmpty()))
            }
        }
    }
}
