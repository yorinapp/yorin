@file:Suppress("ktlint:standard:filename")

package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Card
import androidx.tv.material3.CardDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.ListItem
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.more.settings.screen.browse.ExtensionStoresScreen
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.browse.migration.manga.MigrateMangaScreen
import mihon.feature.jssources.JsReposScreen
import mihon.feature.managesources.ItemIcon
import mihon.feature.managesources.ManageGroup
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManageSectionState
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManageTab
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.RemovalPlan
import mihon.feature.managesources.RemoveDialog
import mihon.feature.managesources.RepoMembership
import mihon.feature.managesources.emptyText
import mihon.feature.managesources.getMoreSection
import mihon.feature.managesources.groupTitle
import mihon.feature.managesources.sectionTitle
import mihon.feature.managesources.settingsScreen
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.jellyfin.ui.SERVER_KIND_SUWAYOMI
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.MediaReposScreen
import mihon.feature.media.ui.extensions.SourcesSection
import mihon.feature.yorinserver.ui.YorinServerTvDialog
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Code
import mihon.icons.materialsymbols.rounded.Dns
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.roundedfilled.Extension
import mihon.icons.materialsymbols.roundedfilled.Folder
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.SettingsIcon
import cafe.adriel.voyager.core.screen.Screen as VoyagerScreen

/**
 * Manage sources on TV: the phone page's repositories, installed sources and servers per tab, as focusable rows. OK
 * opens a row's settings (or its actions), long OK or Menu opens Settings and Remove in a side panel.
 */
class TvManageSourcesScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<ManageSourcesViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val titles by viewModel.libraryTitles.collectAsStateWithLifecycle()
        var tabIndex by rememberSaveable { mutableIntStateOf(0) }
        val tab = ManageTab.entries[tabIndex]
        val sections = state.sections(tab)
        var removing by remember { mutableStateOf<RemovalPlan?>(null) }
        var acting by remember { mutableStateOf<ManagedItem?>(null) }
        var addingServer by remember { mutableStateOf(false) }
        var yorinDialog by remember { mutableStateOf(false) }
        val chip = remember { FocusRequester() }
        // Only when the page opens: coming back from a pushed screen, focus returns to where it was.
        var opened by rememberSaveable { mutableStateOf(false) }
        LaunchedEffect(Unit) {
            if (opened) return@LaunchedEffect
            opened = true
            repeat(10) {
                withFrameNanos {}
                if (runCatching { chip.requestFocus() }.getOrDefault(false)) return@LaunchedEffect
            }
        }
        val open: (VoyagerScreen) -> Unit = { navigator.push(it) }

        TvTheme {
            CompositionLocalProvider(LocalTvContentStart provides 24.dp) {
                Box(Modifier.fillMaxSize().background(TvBackground)) {
                    Column(Modifier.fillMaxSize()) {
                        Row(
                            Modifier.padding(
                                start = LocalTvContentStart.current,
                                end = TvDimens.SafeHorizontal,
                                top = TvDimens.SafeVertical,
                                bottom = 6.dp,
                            ),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Text(
                                stringResource(MR.strings.pref_media_sources),
                                style = MaterialTheme.typography.headlineSmall,
                            )
                            if (state.busy) {
                                CircularProgressIndicator(
                                    Modifier.size(TvDimens.BusyIndicator),
                                    strokeWidth = 2.dp,
                                    color = MaterialTheme.colorScheme.onSurface,
                                )
                            }
                        }
                        TvChips(
                            options = listOf(
                                0 to stringResource(MR.strings.media_mode_manga),
                                1 to stringResource(MR.strings.media_mode_anime),
                                2 to stringResource(MR.strings.media_mode_movies_tv),
                            ),
                            selected = tabIndex,
                            onSelect = { tabIndex = it },
                            selectedFocus = chip,
                        )
                        Box(Modifier.padding(top = 10.dp)) {
                            TvSearchField(
                                query = state.query,
                                onQuery = viewModel::search,
                                onSubmit = viewModel::search,
                                hint = stringResource(MR.strings.action_search),
                                focusOnOpen = false,
                            )
                        }
                        when {
                            !state.loaded -> LoadingRows()
                            sections.isEmpty() -> TvEmpty(
                                stringResource(MR.strings.no_results_found),
                                Modifier.padding(top = TvDimens.EmptyTopInline),
                            )
                            else -> LazyColumn(
                                modifier = Modifier.fillMaxSize().focusGroup(),
                                contentPadding = PaddingValues(bottom = TvDimens.SafeVertical),
                            ) {
                                if (state.query.isBlank()) {
                                    item(key = "${tab.name}-add") {
                                        AddRow(tab, onOpen = open, onAddServer = {
                                            addingServer = true
                                        }, onYorinServer = {
                                            yorinDialog =
                                                true
                                        })
                                    }
                                }
                                sections.forEach { section ->
                                    sectionItems(
                                        tab = tab,
                                        section = section,
                                        all = state.items,
                                        onToggleExpanded = { viewModel.toggleExpanded(section.section) },
                                        onToggleGroup = viewModel::toggleGroup,
                                        onOpen = open,
                                        onActions = { acting = it },
                                        onAddServer = { addingServer = true },
                                    )
                                }
                            }
                        }
                    }
                    SnackbarHost(viewModel.snackbar, Modifier.align(Alignment.BottomCenter))
                }
            }

            acting?.let { item ->
                val settings = settingsScreen(item.ref)
                val choices = listOfNotNull(
                    settings?.let { ACTION_SETTINGS to stringResource(MR.strings.action_settings) },
                    ACTION_REMOVE to stringResource(MR.strings.action_remove),
                )
                TvChoicePanel(
                    title = item.title,
                    choices = choices,
                    current = null,
                    onDismissRequest = { acting = null },
                    onPick = { key ->
                        acting = null
                        if (key == ACTION_SETTINGS && settings != null) {
                            open(settings)
                        } else {
                            removing = viewModel.plan(listOf(item))
                        }
                    },
                )
            }
        }

        if (yorinDialog) YorinServerTvDialog(onClose = { yorinDialog = false }, onOpen = open)
        if (addingServer) {
            AddServerSheet(
                onDismissRequest = { addingServer = false },
                startKind = if (tab == ManageTab.MANGA) SERVER_KIND_SUWAYOMI else 0,
            )
        }
        removing?.let { plan ->
            RemoveDialog(
                plan = plan,
                titlesBySource = titles,
                onDismiss = { removing = null },
                onConfirm = { cascade ->
                    viewModel.remove(plan, cascade)
                    removing = null
                },
                onMigrate = { sourceId ->
                    removing = null
                    navigator.push(MigrateMangaScreen(sourceId))
                },
            )
        }
    }
}

private const val ACTION_SETTINGS = "settings"
private const val ACTION_REMOVE = "remove"

private fun androidx.compose.foundation.lazy.LazyListScope.sectionItems(
    tab: ManageTab,
    section: ManageSectionState,
    all: List<ManagedItem>,
    onToggleExpanded: () -> Unit,
    onToggleGroup: (String) -> Unit,
    onOpen: (VoyagerScreen) -> Unit,
    onActions: (ManagedItem) -> Unit,
    onAddServer: () -> Unit,
) {
    val prefix = "${tab.name}-${section.section.name}"
    item(key = "$prefix-header") {
        SectionHeader(tab, section, onOpen, onAddServer)
    }
    if (section.total == 0) {
        item(key = "$prefix-none") {
            Text(
                stringResource(emptyText(section.section)),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = LocalTvContentStart.current, top = 4.dp, bottom = 8.dp),
            )
        }
    }
    @Composable
    fun row(item: ManagedItem) = ItemRow(
        item = item,
        installedCount = if (item.ref.isRepository) RepoMembership.count(item.ref, all) else null,
        onOpen = onOpen,
        onActions = { onActions(item) },
    )
    if (section.groupHeaders) {
        section.groups.forEach { group ->
            item(key = "$prefix-group-${group.key}") {
                GroupHeader(group, onClick = { onToggleGroup(group.key) })
            }
            items(group.items, key = { "$prefix-${it.ref.key}" }) { row(it) }
        }
    } else {
        items(section.items, key = { "$prefix-${it.ref.key}" }) { row(it) }
    }
    if (section.folds) {
        item(key = "$prefix-fold") {
            Row(Modifier.padding(horizontal = LocalTvContentStart.current - ROW_INSET)) {
                ListItem(
                    selected = false,
                    onClick = onToggleExpanded,
                    modifier = Modifier.fillMaxWidth(),
                    headlineContent = {
                        Text(
                            if (section.hidden > 0) {
                                stringResource(MR.strings.manage_show_all, section.total)
                            } else {
                                stringResource(MR.strings.manage_show_less)
                            },
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.primary,
                        )
                    },
                    colors = rowColors(),
                )
            }
        }
    }
}

private val ROW_INSET = 8.dp

@Composable
private fun SectionHeader(
    tab: ManageTab,
    section: ManageSectionState,
    onOpen: (VoyagerScreen) -> Unit,
    onAddServer: () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(start = LocalTvContentStart.current, end = TvDimens.SafeHorizontal, top = 14.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            "${stringResource(sectionTitle(tab, section.section)).uppercase()} · ${section.total}",
            style = TvEyebrow,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.weight(1f),
        )
        if (section.section == ManageSection.INSTALLED && tab != ManageTab.MANGA) {
            TvButton(
                stringResource(MR.strings.manage_get_more),
                null,
                onClick = { onOpen(MediaExtensionsScreen(getMoreSection(tab))) },
            )
        }
    }
}

@Composable
private fun GroupHeader(group: ManageGroup, onClick: () -> Unit) {
    Row(Modifier.padding(horizontal = LocalTvContentStart.current - ROW_INSET).padding(top = 6.dp)) {
        ListItem(
            selected = false,
            onClick = onClick,
            modifier = Modifier.fillMaxWidth(),
            headlineContent = {
                Text(
                    groupTitle(group),
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            },
            trailingContent = {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(group.total.toString(), style = MaterialTheme.typography.titleSmall)
                    Icon(
                        MaterialSymbols.Rounded.ChevronRight,
                        contentDescription = null,
                        modifier = Modifier.size(24.dp).rotate(if (group.collapsed) 0f else 90f),
                    )
                }
            },
            colors = ListItemDefaults.colors(
                containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f),
                focusedContainerColor = MaterialTheme.colorScheme.onSurface,
                focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
            ),
        )
    }
}

@Composable
private fun rowColors() = ListItemDefaults.colors(
    focusedContainerColor = MaterialTheme.colorScheme.onSurface,
    focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
)

@Composable
private fun ItemRow(
    item: ManagedItem,
    installedCount: Int?,
    onOpen: (VoyagerScreen) -> Unit,
    onActions: () -> Unit,
) {
    val settings = settingsScreen(item.ref)
    val subtitle = listOfNotNull(
        item.problem,
        installedCount?.takeIf { it > 0 }?.let { pluralStringResource(MR.plurals.browse_installed, it, it) },
        item.subtitle.ifBlank { null },
    ).joinToString(" · ")
    Row(Modifier.padding(horizontal = LocalTvContentStart.current - ROW_INSET)) {
        ListItem(
            selected = false,
            onClick = { if (settings != null) onOpen(settings) else onActions() },
            onLongClick = onActions,
            modifier = Modifier
                .fillMaxWidth()
                .onKeyEvent { event ->
                    if (event.key == Key.Menu && event.type == KeyEventType.KeyDown) {
                        onActions()
                        true
                    } else {
                        false
                    }
                },
            leadingContent = { ItemIcon(item, TvDimens.ManageIcon) },
            headlineContent = {
                Text(
                    item.title,
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            },
            supportingContent = if (subtitle.isNotEmpty()) {
                {
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        // Red at rest only: on the white focused row the red keeps its contrast.
                        color = if (item.problem != null) IosColors.Red else LocalContentColorOrMuted(),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            } else {
                null
            },
            colors = rowColors(),
        )
    }
}

@Composable
private fun LocalContentColorOrMuted() = androidx.tv.material3.LocalContentColor.current.copy(alpha = 0.7f)

/** Grey bars where the rows will be, while the lists load. */
@Composable
private fun LoadingRows() {
    Column(
        Modifier.padding(start = LocalTvContentStart.current, end = TvDimens.SafeHorizontal, top = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        repeat(5) {
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(TvDimens.ManageRowPlaceholder)
                    .clip(RoundedCornerShape(12.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f)),
            )
        }
    }
}

/** One thing a user can add on [tab], and what it is. */
private class AddChoice(
    val title: StringResource,
    val about: StringResource,
    val icon: ImageVector,
    val color: Color,
    val yorin: Boolean = false,
    val open: () -> VoyagerScreen?,
)

/** Everything a tab can add, each saying what it is: Stremio add-ons, Nuvio and SkyStream plugins, repositories, servers. */
private fun addChoices(tab: ManageTab): List<AddChoice> {
    val server = AddChoice(
        if (tab == ManageTab.MANGA) MR.strings.manage_kind_suwayomi else MR.strings.hub_servers,
        if (tab == ManageTab.MANGA) MR.strings.tvui_add_suwayomi_about else MR.strings.tvui_add_servers_about,
        MaterialSymbols.RoundedFilled.Folder,
        IosColors.Teal,
    ) { null }
    val yorin = AddChoice(
        MR.strings.yorin_server_connect,
        MR.strings.yorin_server_tv_add_about,
        MaterialSymbols.Rounded.Dns,
        IosColors.Pink,
        yorin = true,
    ) { null }
    val addon = AddChoice(
        MR.strings.hub_addons,
        MR.strings.tvui_add_addon_about,
        MaterialSymbols.Rounded.Hub,
        IosColors.Purple,
    ) { MediaExtensionsScreen(SourcesSection.ADDONS, true) }
    val mediaRepo = AddChoice(
        MR.strings.tvui_add_media_repo,
        MR.strings.tvui_add_media_repo_about,
        MaterialSymbols.RoundedFilled.Extension,
        IosColors.Blue,
    ) { MediaReposScreen() }
    return when (tab) {
        ManageTab.MANGA -> listOf(
            AddChoice(
                MR.strings.tvui_add_apk,
                MR.strings.tvui_add_apk_about,
                MaterialSymbols.RoundedFilled.Extension,
                IosColors.Blue,
            ) { ExtensionStoresScreen() },
            AddChoice(
                MR.strings.tvui_add_js,
                MR.strings.tvui_add_js_about,
                MaterialSymbols.Rounded.Code,
                IosColors.Orange,
            ) { JsReposScreen() },
            server,
            yorin,
        )
        ManageTab.ANIME -> listOf(mediaRepo, addon, server, yorin)
        ManageTab.MOVIES_TV -> listOf(
            addon,
            AddChoice(
                MR.strings.tvui_add_plugins,
                MR.strings.tvui_add_plugins_about,
                MaterialSymbols.Rounded.Code,
                IosColors.Indigo,
            ) { MediaExtensionsScreen(SourcesSection.PLUGINS, true) },
            mediaRepo,
            server,
            yorin,
        )
    }
}

@Composable
private fun AddRow(
    tab: ManageTab,
    onOpen: (VoyagerScreen) -> Unit,
    onAddServer: () -> Unit,
    onYorinServer: () -> Unit,
) {
    Column(Modifier.padding(top = 14.dp)) {
        Text(
            stringResource(MR.strings.tvui_add_heading).uppercase(),
            style = TvEyebrow,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(start = LocalTvContentStart.current, bottom = 8.dp),
        )
        LazyRow(
            contentPadding = PaddingValues(start = LocalTvContentStart.current, end = TvDimens.SafeHorizontal),
            horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
            modifier = Modifier.focusGroup(),
        ) {
            items(addChoices(tab), key = { it.title.resourceId }) { choice ->
                Card(
                    onClick = { choice.open()?.let(onOpen) ?: if (choice.yorin) onYorinServer() else onAddServer() },
                    modifier = Modifier.width(TvDimens.AddCardWidth).height(TvDimens.AddCardHeight),
                    shape = CardDefaults.shape(RoundedCornerShape(12.dp)),
                    colors = CardDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                    scale = CardDefaults.scale(focusedScale = 1.04f),
                    border = tvFocusBorder(),
                    glow = tvFocusGlow(choice.color),
                ) {
                    Row(
                        Modifier.fillMaxSize().padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        SettingsIcon(choice.icon, choice.color, size = TvDimens.ManageIcon)
                        Column(Modifier.weight(1f)) {
                            Text(
                                stringResource(choice.title),
                                style = MaterialTheme.typography.titleSmall,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                stringResource(choice.about),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Icon(
                            MaterialSymbols.Rounded.Add,
                            contentDescription = null,
                            modifier = Modifier.size(22.dp),
                        )
                    }
                }
            }
        }
    }
}
