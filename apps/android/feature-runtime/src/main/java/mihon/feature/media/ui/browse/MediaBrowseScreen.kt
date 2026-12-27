package mihon.feature.media.ui.browse

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.tachiyomi.ui.main.LaunchReadyHost
import mihon.app.di.appGraph
import mihon.feature.browse.modern.BrowseStyleDialog
import mihon.feature.browse.modern.CustomizeBrowseSheet
import mihon.feature.browse.modern.ModernAnimeContent
import mihon.feature.browse.modern.ModernTvContent
import mihon.feature.browse.modern.StyledBrowse
import mihon.feature.browse.modern.browseAccent
import mihon.feature.browse.modern.browseOptions
import mihon.feature.managesources.ExtensionsScreen
import mihon.feature.managesources.extensionsTabOf
import mihon.feature.media.discover.schedule.ScheduleScreen
import mihon.feature.media.discover.ui.DiscoverContent
import mihon.feature.media.runtime.InstalledMediaSource
import mihon.feature.media.servers.ConnectedServersSection
import mihon.feature.media.servers.ServerScope
import mihon.feature.media.servers.rememberServerEntries
import mihon.feature.media.stremio.ui.StremioSourcesList
import mihon.feature.media.stremio.ui.TvDiscoverContent
import mihon.feature.media.ui.MediaChips
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.UnverifiedBadge
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.MediaSourceGroups
import mihon.feature.media.ui.extensions.SourcesSection
import mihon.feature.sources.browse.BrowseSourcesBody
import mihon.feature.sources.browse.browseSourcesOverflow
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.CalendarMonth
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.rounded.SmartDisplay
import mihon.icons.materialsymbols.rounded.Storage
import mihon.icons.materialsymbols.roundedfilled.Extension
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.util.collectAsState as collectPreferenceAsState

/**
 * The Browse tab in a media mode: a Discover · Sources segment (the last one is remembered). Anime's sources are
 * the installed media sources, Movies & TV's the Stremio add-ons.
 */
@Composable
fun MediaBrowseScreen(mode: MediaMode) {
    val context = LocalContext.current
    LaunchedEffect(Unit) { (context as? LaunchReadyHost)?.ready = true }
    StyledBrowse(traditional = { TraditionalMediaBrowse(mode) }, modern = { ModernMediaBrowse(mode) })
}

/**
 * Modern Browse in a media mode: Discover (the page of shelves) | Sources. Schedule (anime) is in the "…" menu.
 */
@Composable
private fun ModernMediaBrowse(mode: MediaMode) {
    val navigator = LocalNavigator.currentOrThrow
    var picking by rememberSaveable { mutableStateOf(false) }
    var customizing by rememberSaveable { mutableStateOf(false) }
    val discoverPreferences = LocalContext.current.appGraph.discoverPreferences
    val segment by discoverPreferences.browseSegment.collectPreferenceAsState()
    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.browse),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                actions = {
                    AppBarActions(
                        browseOptions(mode, onStyle = { picking = true }, onCustomize = { customizing = true }) +
                            listOfNotNull(
                                AppBar.OverflowAction(
                                    title = stringResource(MR.strings.schedule_title),
                                    onClick = { navigator.push(ScheduleScreen()) },
                                ).takeIf { mode == MediaMode.ANIME },
                            ) + browseSourcesOverflow(showAdd = segment == 1),
                    )
                },
                bottomContent = { DiscoverSourcesPicker(segment, discoverPreferences.browseSegment::set) },
            )
        },
    ) { padding ->
        when {
            segment == 1 -> BrowseSourcesBody(mode, padding)
            mode == MediaMode.MOVIES_TV -> ModernTvContent(padding, onCustomize = { customizing = true })
            else -> ModernAnimeContent(padding, onCustomize = { customizing = true })
        }
    }
    if (picking) BrowseStyleDialog(onDismissRequest = { picking = false })
    if (customizing) CustomizeBrowseSheet(mode, onDismissRequest = { customizing = false })
}

/** The Discover | Sources control of Modern Browse. */
@Composable
fun DiscoverSourcesPicker(segment: Int, onSelect: (Int) -> Unit) {
    SegmentedPicker(
        options = listOf(
            stringResource(MR.strings.discover_title),
            stringResource(MR.strings.media_segment_sources),
        ),
        selectedIndex = segment.coerceIn(0, 1),
        onSelect = onSelect,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 8.dp),
    )
}

/** Traditional Browse in a media mode opens on the sources list. */
@Composable
private fun TraditionalMediaBrowse(mode: MediaMode) {
    val navigator = LocalNavigator.currentOrThrow
    var picking by rememberSaveable { mutableStateOf(false) }
    var customizing by rememberSaveable { mutableStateOf(false) }
    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.browse),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                actions = {
                    AppBarActions(
                        browseOptions(mode, onStyle = { picking = true }, onCustomize = { customizing = true }) +
                            listOfNotNull(
                                AppBar.OverflowAction(
                                    title = stringResource(MR.strings.schedule_title),
                                    onClick = { navigator.push(ScheduleScreen()) },
                                ).takeIf { mode == MediaMode.ANIME },
                            ) + browseSourcesOverflow(),
                    )
                },
            )
        },
    ) { padding -> BrowseSourcesBody(mode, padding) }
    if (picking) BrowseStyleDialog(onDismissRequest = { picking = false })
    if (customizing) CustomizeBrowseSheet(mode, onDismissRequest = { customizing = false })
}

/** The source's icon, for headers. */
@Composable
fun MediaSourceIcon(source: InstalledMediaSource?, modifier: Modifier = Modifier) {
    AsyncImage(
        model = source?.icon ?: source?.entry?.iconUrl,
        contentDescription = null,
        modifier = modifier
            .size(28.dp)
            .clip(RoundedCornerShape(7.dp)),
    )
}
