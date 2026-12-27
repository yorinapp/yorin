package mihon.feature.managesources

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.browse.extension.ExtensionsViewModel
import eu.kanade.tachiyomi.ui.browse.extension.extensionsTab
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.SourcesHub
import mihon.feature.media.ui.extensions.SourcesSectionPage
import mihon.feature.novels.ui.NovelManageSources
import mihon.feature.novels.ui.NovelSourcesViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Storage
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection

/** The pages of the Extensions page: one per kind, and All, which points at each. */
enum class ExtensionsTab { ALL, MANGA, ANIME, MOVIES_TV, NOVELS }

/** The Browse screen's Extensions page of [mode]: the tab that holds that kind's repositories and sources. */
fun extensionsTabOf(mode: MediaMode): ExtensionsTab = when (mode) {
    MediaMode.MANGA -> ExtensionsTab.MANGA
    MediaMode.ANIME -> ExtensionsTab.ANIME
    MediaMode.MOVIES_TV -> ExtensionsTab.MOVIES_TV
    MediaMode.NOVELS -> ExtensionsTab.NOVELS
}

/**
 * Extensions: one place for every kind's repositories, installed sources, updates and what is available (as the
 * desktop's Manage sources). Each Browse screen opens it on its own tab; a tab reuses that kind's existing page.
 */
class ExtensionsScreen(private val initialTab: ExtensionsTab = ExtensionsTab.ALL) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        var tabIndex by rememberSaveable { mutableIntStateOf(initialTab.ordinal) }
        val tab = ExtensionsTab.entries[tabIndex]
        // The manga list's own bar actions (filter, stores) belong to the bar of this page while its tab shows.
        val extensionsViewModel = metroViewModel<ExtensionsViewModel>()
        val mangaTab = extensionsTab(extensionsViewModel)
        val mangaSnackbar = remember { SnackbarHostState() }
        Scaffold(
            topBar = {
                Column {
                    AppBar(
                        title = stringResource(MR.strings.label_extensions),
                        navigateUp = navigator::pop,
                        actions = {
                            if (tab == ExtensionsTab.MANGA) AppBarActions(mangaTab.actions)
                        },
                    )
                    Row(
                        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        ExtensionsTab.entries.forEach { entry ->
                            FilterPill(
                                selected = entry == tab,
                                onClick = { tabIndex = entry.ordinal },
                                label = { Text(entry.label()) },
                            )
                        }
                    }
                }
            },
        ) { padding ->
            Column(Modifier.fillMaxSize().padding(padding)) {
                when (tab) {
                    ExtensionsTab.ALL -> AllKinds(onOpen = { tabIndex = it.ordinal })
                    ExtensionsTab.MANGA -> Box(Modifier.fillMaxSize()) {
                        mangaTab.content(PaddingValues(), mangaSnackbar)
                        SnackbarHost(mangaSnackbar, Modifier.align(Alignment.BottomCenter))
                    }
                    ExtensionsTab.ANIME -> SourcesSectionPage(startAdding = false, embedded = true)
                    ExtensionsTab.MOVIES_TV -> SourcesHub(
                        onOpen = { section, add -> navigator.push(MediaExtensionsScreen(section, add)) },
                        embedded = true,
                    )
                    ExtensionsTab.NOVELS -> NovelManageSources(embedded = true)
                }
            }
        }
    }
}

@Composable
private fun ExtensionsTab.label(): String = stringResource(
    when (this) {
        ExtensionsTab.ALL -> MR.strings.all
        ExtensionsTab.MANGA -> MR.strings.media_mode_manga
        ExtensionsTab.ANIME -> MR.strings.media_mode_anime
        ExtensionsTab.MOVIES_TV -> MR.strings.media_mode_movies_tv
        ExtensionsTab.NOVELS -> MR.strings.media_mode_novels
    },
)

/** All: a row per kind (its tab) and the existing repository and server manager of each. */
@Composable
private fun AllKinds(onOpen: (ExtensionsTab) -> Unit) {
    val navigator = LocalNavigator.currentOrThrow
    val manage = metroViewModel<ManageSourcesViewModel>()
    val managed by manage.state.collectAsStateWithLifecycle()
    val novels = metroViewModel<NovelSourcesViewModel>()
    val novelState by novels.state.collectAsStateWithLifecycle()
    fun installed(tab: ManageTab) =
        managed.sections(tab).firstOrNull { it.section == ManageSection.INSTALLED }?.total ?: 0
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(top = 8.dp, bottom = 24.dp)) {
        item(key = "kinds") {
            GroupedSection {
                val kinds = listOf(
                    Triple(ExtensionsTab.MANGA, MaterialSymbols.Rounded.Book, MediaMode.MANGA),
                    Triple(ExtensionsTab.ANIME, MaterialSymbols.Rounded.Public, MediaMode.ANIME),
                    Triple(ExtensionsTab.MOVIES_TV, MaterialSymbols.Rounded.Public, MediaMode.MOVIES_TV),
                    Triple(ExtensionsTab.NOVELS, MaterialSymbols.Rounded.Book, MediaMode.NOVELS),
                )
                kinds.forEachIndexed { index, (tab, icon, _) ->
                    if (index > 0) GroupedDivider()
                    val count = when (tab) {
                        ExtensionsTab.MANGA -> installed(ManageTab.MANGA)
                        ExtensionsTab.ANIME -> installed(ManageTab.ANIME)
                        ExtensionsTab.MOVIES_TV -> installed(ManageTab.MOVIES_TV)
                        else -> novelState.installed.size
                    }
                    GroupedRow(
                        title = tab.label(),
                        icon = icon,
                        value = stringResource(MR.strings.novels_installed_count, count),
                        onClick = { onOpen(tab) },
                    )
                }
            }
        }
        item(key = "repositories") {
            GroupedSection(modifier = Modifier.padding(top = 16.dp)) {
                GroupedRow(
                    title = stringResource(MR.strings.manage_sources),
                    icon = MaterialSymbols.Rounded.Storage,
                    onClick = { navigator.push(ManageSourcesScreen(MediaMode.MANGA)) },
                )
            }
        }
    }
}
