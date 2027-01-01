package mihon.feature.managesources

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.browse.components.ExtensionIcon
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.more.settings.screen.browse.ExtensionStoresScreen
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.extension.model.Extension
import eu.kanade.tachiyomi.ui.browse.extension.details.ExtensionDetailsScreen
import eu.kanade.tachiyomi.ui.browse.migration.manga.MigrateMangaScreen
import eu.kanade.tachiyomi.util.system.copyToClipboard
import mihon.feature.jssources.JsReposScreen
import mihon.feature.media.aniyomi.AniyomiSourcePreferencesScreen
import mihon.feature.media.cloudstream.ui.CloudStreamIcon
import mihon.feature.media.cloudstream.ui.CloudStreamRepoScreen
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.jellyfin.ui.MediaServerScreen
import mihon.feature.media.jellyfin.ui.SERVER_KIND_SUWAYOMI
import mihon.feature.media.shares.ui.ShareFolderScreen
import mihon.feature.media.stremio.ui.StremioAddonScreen
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.MediaReposScreen
import mihon.feature.media.ui.extensions.MediaSourceSettingsScreen
import mihon.feature.media.ui.extensions.SourcesSection
import mihon.feature.novels.ui.NovelManageSources
import mihon.feature.suwayomi.ui.SuwayomiServerScreen
import mihon.feature.yorinserver.ui.YorinServerScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Dns
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.rounded.RadioButtonChecked
import mihon.icons.materialsymbols.rounded.RadioButtonUnchecked
import mihon.icons.materialsymbols.rounded.Storage
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvMenuKey
import cafe.adriel.voyager.core.screen.Screen as VoyagerScreen

/** One place for the repositories, installed sources and servers of Manga, Anime and Movies & TV. */
class ManageSourcesScreen(private val mode: MediaMode = MediaMode.MANGA) : Screen() {

    @Composable
    override fun Content() {
        if (mode == MediaMode.NOVELS) {
            NovelManageSources()
            return
        }
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<ManageSourcesViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val titles by viewModel.libraryTitles.collectAsStateWithLifecycle()
        var tabIndex by rememberSaveable { mutableIntStateOf(mode.ordinal) }
        val tab = ManageTab.entries[tabIndex]
        var removing by remember { mutableStateOf<RemovalPlan?>(null) }
        val selecting = state.selection != null
        val sections = state.sections(tab)

        Scaffold(
            topBar = {
                AppBar(
                    title = stringResource(MR.strings.manage_sources),
                    navigateUp = navigator::pop,
                    actions = {
                        if (state.busy) {
                            CircularProgressIndicator(
                                Modifier.size(20.dp).align(Alignment.CenterVertically),
                                strokeWidth = 2.dp,
                            )
                        }
                        TextButton(onClick = {
                            if (selecting) viewModel.endSelection() else viewModel.startSelection()
                        }) {
                            Text(stringResource(if (selecting) MR.strings.action_cancel else MR.strings.manage_select))
                        }
                    },
                )
            },
            bottomBar = {
                if (selecting) {
                    SelectionBar(
                        count = state.selected.size,
                        onSelectAll = { viewModel.selectAll(sections.flatMap { it.items }) },
                        onRemove = { removing = viewModel.plan(state.selected) },
                    )
                }
            },
            snackbarHost = { SnackbarHost(viewModel.snackbar) },
        ) { padding ->
            Column(Modifier.padding(padding)) {
                SegmentedPicker(
                    options = listOf(
                        stringResource(MR.strings.media_mode_manga),
                        stringResource(MR.strings.media_mode_anime),
                        stringResource(MR.strings.media_mode_movies_tv),
                    ),
                    selectedIndex = tabIndex,
                    onSelect = { tabIndex = it },
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                )
                IosSearchField(
                    query = state.query,
                    onQueryChange = viewModel::search,
                    placeholder = stringResource(MR.strings.action_search),
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                )
                when {
                    !state.loaded -> LoadingScreen()
                    sections.isEmpty() -> EmptyScreen(
                        message = stringResource(MR.strings.no_results_found),
                        icon = MaterialSymbols.Rounded.Storage,
                    )
                    else -> LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
                        sections.forEach { section ->
                            item(key = "${tab.name}-${section.section.name}") {
                                SectionContent(
                                    tab = tab,
                                    state = section,
                                    all = state.items,
                                    selection = state.selection,
                                    onToggleExpanded = { viewModel.toggleExpanded(section.section) },
                                    onToggleGroup = viewModel::toggleGroup,
                                    onToggleSelected = viewModel::toggleSelected,
                                    onSelect = viewModel::startSelection,
                                    onRemove = { removing = viewModel.plan(listOf(it)) },
                                    onOpen = { screen -> navigator.push(screen) },
                                )
                            }
                        }
                    }
                }
            }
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

@Composable
private fun SectionContent(
    tab: ManageTab,
    state: ManageSectionState,
    all: List<ManagedItem>,
    selection: Set<String>?,
    onToggleExpanded: () -> Unit,
    onToggleGroup: (String) -> Unit,
    onToggleSelected: (ManagedItem) -> Unit,
    onSelect: (ManagedItem) -> Unit,
    onRemove: (ManagedItem) -> Unit,
    onOpen: (VoyagerScreen) -> Unit,
) {
    val title = stringResource(sectionTitle(tab, state.section))

    @Composable
    fun RowFor(item: ManagedItem) = ItemRow(
        item = item,
        installedCount = if (item.ref.isRepository) RepoMembership.count(item.ref, all) else null,
        selected = selection?.contains(item.ref.key),
        onToggleSelected = { onToggleSelected(item) },
        onSelect = { onSelect(item) },
        onRemove = { onRemove(item) },
        settings = settingsScreen(item.ref),
        onOpen = onOpen,
    )
    Column {
        GroupedSectionHeader(
            title = "$title (${state.total})",
            trailing = { SectionAction(tab, state.section, onOpen) },
        )
        if (state.groupHeaders) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                state.groups.forEach { group ->
                    GroupedSection {
                        GroupHeaderRow(group, onClick = { onToggleGroup(group.key) })
                        group.items.forEach { item ->
                            GroupedDivider(startInset = 60.dp)
                            RowFor(item)
                        }
                    }
                }
            }
            return@Column
        }
        GroupedSection {
            if (state.items.isEmpty()) {
                Text(
                    stringResource(emptyText(state.section)),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(16.dp),
                )
            }
            state.items.forEachIndexed { index, item ->
                if (index > 0) GroupedDivider(startInset = 60.dp)
                RowFor(item)
            }
            if (state.folds) {
                GroupedDivider(startInset = 16.dp)
                Text(
                    text = if (state.hidden > 0) {
                        stringResource(MR.strings.manage_show_all, state.total)
                    } else {
                        stringResource(MR.strings.manage_show_less)
                    },
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(onClick = onToggleExpanded)
                        .padding(horizontal = 16.dp, vertical = 13.dp),
                )
            }
        }
    }
}

/** Add a repository or a server, or get more sources, from the section header. */
@Composable
private fun SectionAction(tab: ManageTab, section: ManageSection, onOpen: (VoyagerScreen) -> Unit) {
    var choosing by remember { mutableStateOf(false) }
    var addingServer by remember { mutableStateOf(false) }
    when (section) {
        ManageSection.REPOSITORIES -> Box {
            val choices = repoChoices(tab)
            TextButton(
                onClick = { if (choices.size == 1) onOpen(choices.single().second()) else choosing = true },
            ) { Text(stringResource(MR.strings.action_add)) }
            DropdownMenu(expanded = choosing, offset = DpOffset.Zero, onDismissRequest = { choosing = false }) {
                choices.forEach { (label, screen) ->
                    DropdownMenuItem(
                        text = { Text(stringResource(label)) },
                        onClick = {
                            choosing = false
                            onOpen(screen())
                        },
                    )
                }
            }
        }
        ManageSection.INSTALLED -> if (tab != ManageTab.MANGA) {
            TextButton(onClick = { onOpen(MediaExtensionsScreen(getMoreSection(tab))) }) {
                Text(stringResource(MR.strings.manage_get_more))
            }
        }
        ManageSection.SERVERS -> TextButton(onClick = { addingServer = true }) {
            Text(stringResource(MR.strings.action_add))
        }
    }
    if (addingServer) {
        AddServerSheet(
            onDismissRequest = { addingServer = false },
            startKind = if (tab == ManageTab.MANGA) SERVER_KIND_SUWAYOMI else 0,
        )
    }
}

/** The screens a section's Add button can open: a repository kind each. */
internal fun repoChoices(tab: ManageTab): List<Pair<dev.icerock.moko.resources.StringResource, () -> VoyagerScreen>> =
    when (tab) {
        ManageTab.MANGA -> listOf(
            MR.strings.manage_add_apk_repo to { ExtensionStoresScreen() },
            MR.strings.manage_add_js_repo to { JsReposScreen() },
        )
        ManageTab.ANIME -> listOf(MR.strings.manage_add_source_repo to { MediaReposScreen() })
        ManageTab.MOVIES_TV -> listOf(
            MR.strings.manage_add_source_repo to { MediaReposScreen() },
            MR.strings.manage_add_plugin_repo to { MediaExtensionsScreen(SourcesSection.PLUGINS, true) },
        )
    }

/** What "Get more" opens on the Anime and Movies & TV tabs. */
internal fun getMoreSection(tab: ManageTab) =
    if (tab == ManageTab.MOVIES_TV) SourcesSection.ADDONS else SourcesSection.SOURCES

internal fun sectionTitle(tab: ManageTab, section: ManageSection) = when (section) {
    ManageSection.REPOSITORIES -> MR.strings.media_repositories
    ManageSection.INSTALLED ->
        if (tab == ManageTab.MANGA) MR.strings.manage_section_extensions else MR.strings.manage_section_sources
    ManageSection.SERVERS -> MR.strings.manage_section_servers
}

internal fun settingsScreen(ref: ManagedRef): VoyagerScreen? = when (ref) {
    is ManagedRef.MangaExtension -> ExtensionDetailsScreen(ref.pkgName)
    is ManagedRef.MediaSource -> MediaSourceSettingsScreen(ref.sourceId)
    is ManagedRef.StremioAddon -> StremioAddonScreen(ref.addonKey)
    is ManagedRef.JsExtension -> ref.pkg.takeIf { mihon.feature.jssources.ShimFormat.ofPkg(it) != null }
        ?.let { mihon.feature.jssources.ShimSourceScreen(it) }
    is ManagedRef.HayaseSource -> mihon.feature.media.hayase.HayaseSourceScreen(ref.sourceId)
    is ManagedRef.NovelPlugin ->
        mihon.feature.hosts.IReaderSettingsScreen(ref.pluginId).takeIf { ref.pluginId.startsWith("ireader.") }
    is ManagedRef.AniyomiExtension -> ref.settingsSourceId?.let(::AniyomiSourcePreferencesScreen)
    is ManagedRef.PluginRepo -> MediaExtensionsScreen(SourcesSection.PLUGINS)
    is ManagedRef.CloudStreamRepo -> CloudStreamRepoScreen(ref.url)
    is ManagedRef.MediaServer -> MediaServerScreen(ref.sourceId)
    is ManagedRef.Share -> ShareFolderScreen(ref.sourceId, "/")
    is ManagedRef.SuwayomiServer -> SuwayomiServerScreen(ref.serverId)
    is ManagedRef.YorinServer -> YorinServerScreen(ref.serverId)
    else -> null
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ItemRow(
    item: ManagedItem,
    installedCount: Int?,
    selected: Boolean?,
    onToggleSelected: () -> Unit,
    onSelect: () -> Unit,
    onRemove: () -> Unit,
    settings: VoyagerScreen?,
    onOpen: (VoyagerScreen) -> Unit,
) {
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    val onLongClick: () -> Unit = {
        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        if (selected != null) onToggleSelected() else menu = true
    }
    Box {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .tvMenuKey(onLongClick)
                .combinedClickable(
                    onClick = {
                        when {
                            selected != null -> onToggleSelected()
                            settings != null -> onOpen(settings)
                            else -> menu = true
                        }
                    },
                    onLongClick = onLongClick,
                )
                .defaultMinSize(minHeight = 56.dp)
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (selected != null) {
                Icon(
                    if (selected) {
                        MaterialSymbols.Rounded.RadioButtonChecked
                    } else {
                        MaterialSymbols.Rounded.RadioButtonUnchecked
                    },
                    contentDescription = null,
                    tint = if (selected) IosColors.Blue else MaterialTheme.colorScheme.outline,
                    modifier = Modifier.size(22.dp),
                )
            }
            ItemIcon(item)
            Column(Modifier.weight(1f)) {
                Text(item.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val subtitle = listOfNotNull(
                    item.problem,
                    installedCount?.takeIf {
                        it > 0
                    }?.let { pluralStringResource(MR.plurals.browse_installed, it, it) },
                    item.subtitle.ifBlank { null },
                ).joinToString(" · ")
                if (subtitle.isNotEmpty()) {
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = if (item.problem != null) IosColors.Red else MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        DropdownMenu(expanded = menu, offset = DpOffset.Zero, onDismissRequest = { menu = false }) {
            if (settings != null) {
                DropdownMenuItem(
                    text = { Text(stringResource(MR.strings.action_settings)) },
                    onClick = {
                        menu = false
                        onOpen(settings)
                    },
                )
            }
            repoUrl(item.ref)?.let { url ->
                DropdownMenuItem(
                    text = { Text(stringResource(MR.strings.action_copy_link)) },
                    onClick = {
                        menu = false
                        context.copyToClipboard(url, url)
                    },
                )
            }
            DropdownMenuItem(
                text = { Text(stringResource(MR.strings.manage_select)) },
                onClick = {
                    menu = false
                    onSelect()
                },
            )
            DropdownMenuItem(
                text = { Text(stringResource(MR.strings.action_remove), color = IosColors.Red) },
                isDestructive = true,
                onClick = {
                    menu = false
                    onRemove()
                },
            )
        }
    }
}

private fun repoUrl(ref: ManagedRef): String? = when (ref) {
    is ManagedRef.MangaRepo -> ref.indexUrl
    is ManagedRef.JsRepo -> ref.url
    is ManagedRef.AidokuRepo -> ref.url
    is ManagedRef.MediaRepo -> ref.url
    is ManagedRef.PluginRepo -> ref.url
    is ManagedRef.CloudStreamRepo -> ref.url
    is ManagedRef.NovelRepo -> ref.url
    is ManagedRef.ShosetsuRepo -> ref.url
    is ManagedRef.IReaderRepo -> ref.url
    else -> null
}

@Composable
internal fun ItemIcon(item: ManagedItem, size: Dp = 32.dp) {
    if (item.icon == null && item.ref is ManagedRef.CloudStreamRepo) return CloudStreamIcon(size)
    val modifier = Modifier.size(size).clip(RoundedCornerShape(size / 4))
    when (val icon = item.icon) {
        is Extension -> ExtensionIcon(icon, modifier)
        null -> Box(
            modifier.background(MaterialTheme.colorScheme.surfaceContainerHighest),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                when {
                    item.ref.isRepository -> MaterialSymbols.Rounded.Storage
                    item.section == ManageSection.SERVERS -> MaterialSymbols.Rounded.Dns
                    else -> MaterialSymbols.Rounded.Hub
                },
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(18.dp),
            )
        }
        else -> AsyncImage(model = icon, contentDescription = null, modifier = modifier)
    }
}

@Composable
internal fun SelectionBar(count: Int, onSelectAll: () -> Unit, onRemove: () -> Unit) {
    Column(Modifier.background(MaterialTheme.colorScheme.card).navigationBarsPadding()) {
        HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.outlineVariant)
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(onClick = onSelectAll) { Text(stringResource(MR.strings.action_select_all)) }
            Spacer(Modifier.weight(1f))
            TextButton(onClick = onRemove, enabled = count > 0) {
                Text(
                    stringResource(MR.strings.manage_remove_selected, count),
                    color = if (count > 0) IosColors.Red else MaterialTheme.colorScheme.outline,
                )
            }
        }
    }
}

/**
 * Confirms a removal: what goes, whether a repository's installed sources go with it (on by default), and which
 * library titles use a removed source. Manga titles can be migrated first; titles always stay in the library.
 */
@Composable
internal fun RemoveDialog(
    plan: RemovalPlan,
    titlesBySource: Map<Long, Long>,
    onDismiss: () -> Unit,
    onConfirm: (cascade: Boolean) -> Unit,
    onMigrate: (sourceId: Long) -> Unit,
    /** Worded as an uninstall (one installed source), as from a source row's menu. */
    uninstall: Boolean = false,
) {
    var cascade by rememberSaveable { mutableStateOf(true) }
    val all = plan.repos + plan.items
    val uses = plan.libraryUse(cascade, titlesBySource)
    AlertDialog(
        isDestructive = true,
        onDismissRequest = onDismiss,
        modifier = Modifier.tvFocusOnEnter(),
        title = {
            Text(
                if (all.size == 1) {
                    stringResource(
                        if (uninstall) MR.strings.manage_uninstall_title else MR.strings.manage_remove_title,
                        all.single().title,
                    )
                } else {
                    stringResource(MR.strings.manage_remove_all_title, all.size)
                },
            )
        },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (plan.repos.isNotEmpty() && (plan.cascade.isEmpty() || !cascade)) {
                    Text(stringResource(MR.strings.media_repo_remove_message))
                }
                if (plan.cascade.isNotEmpty()) {
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable { cascade = !cascade },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Checkbox(checked = cascade, onCheckedChange = { cascade = it })
                        Text(pluralStringResource(MR.plurals.manage_also_remove, plan.cascade.size, plan.cascade.size))
                    }
                }
                if (plan.items.any { it.section == ManageSection.SERVERS }) {
                    Text(stringResource(MR.strings.manage_remove_server_note))
                }
                if (plan.systemUninstalls(cascade) > 0) {
                    Text(
                        stringResource(MR.strings.manage_remove_system_note),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                uses.forEach { use ->
                    val manga = use.item.ref is ManagedRef.MangaExtension ||
                        use.item.ref is ManagedRef.JsExtension ||
                        use.item.ref is ManagedRef.AidokuExtension ||
                        use.item.ref is ManagedRef.SuwayomiServer ||
                        use.item.ref is ManagedRef.YorinServer
                    Column {
                        Text(
                            pluralStringResource(
                                MR.plurals.manage_library_use,
                                use.titles.toInt(),
                                use.titles.toInt(),
                                use.item.title,
                            ),
                            style = MaterialTheme.typography.bodyMedium,
                        )
                        Text(
                            stringResource(
                                if (manga) {
                                    MR.strings.manage_remove_titles_stay
                                } else {
                                    MR.strings.manage_remove_titles_stay_media
                                },
                            ),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (manga) {
                            TextButton(onClick = { onMigrate(use.sourceId) }, contentPadding = PaddingValues(0.dp)) {
                                Text(stringResource(MR.strings.action_migrate))
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { onConfirm(cascade) }) {
                Text(
                    stringResource(if (uninstall) MR.strings.ext_uninstall else MR.strings.action_remove),
                    color = IosColors.Red,
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) }
        },
    )
}

/** What an empty section says: servers aren't added through a repository. */
internal fun emptyText(section: ManageSection) =
    if (section == ManageSection.SERVERS) MR.strings.hub_servers_empty else MR.strings.manage_nothing_yet

/** What rows without a repository are grouped as. */
internal fun kindTitle(ref: ManagedRef): dev.icerock.moko.resources.StringResource = when (ref) {
    is ManagedRef.MangaRepo -> MR.strings.manage_group_apk_repos
    is ManagedRef.JsRepo -> MR.strings.manage_group_js_repos
    is ManagedRef.AidokuRepo -> MR.strings.manage_group_aidoku_repos
    is ManagedRef.MediaRepo -> MR.strings.manage_group_media_repos
    is ManagedRef.PluginRepo -> MR.strings.hub_plugins
    is ManagedRef.CloudStreamRepo -> MR.strings.cs_badge
    is ManagedRef.MangaExtension -> MR.strings.label_extensions
    is ManagedRef.JsExtension -> MR.strings.tvui_add_js
    is ManagedRef.AidokuExtension -> MR.strings.src_kind_aidoku
    is ManagedRef.MediaSource -> MR.strings.hub_sources
    is ManagedRef.HayaseSource -> MR.strings.src_kind_hayase
    is ManagedRef.AniyomiExtension -> MR.strings.media_repo_format_aniyomi
    is ManagedRef.StremioAddon -> MR.strings.hub_addons
    is ManagedRef.NovelRepo -> MR.strings.manage_group_novel_repos
    is ManagedRef.NovelPlugin -> MR.strings.media_mode_novels
    is ManagedRef.ShosetsuRepo -> MR.strings.manage_group_shosetsu_repos
    is ManagedRef.IReaderRepo -> MR.strings.manage_group_ireader_repos
    is ManagedRef.KotatsuFile -> MR.strings.manage_group_kotatsu
    is ManagedRef.ShosetsuExtension -> MR.strings.manage_kind_shosetsu
    is ManagedRef.IReaderExtension -> MR.strings.manage_kind_ireader
    is ManagedRef.OpdsServer -> MR.strings.manage_group_opds
    is ManagedRef.MediaServer -> MR.strings.manage_group_media_servers
    is ManagedRef.Share -> MR.strings.manage_group_shares
    is ManagedRef.SuwayomiServer -> MR.strings.manage_group_suwayomi
    is ManagedRef.YorinServer -> MR.strings.yorin_server_group
}

/** A group's header: its repository's name, or its kind for rows from none. */
@Composable
internal fun groupTitle(group: ManageGroup): String = group.repoTitle ?: stringResource(kindTitle(group.sample.ref))

@Composable
private fun GroupHeaderRow(group: ManageGroup, onClick: () -> Unit) {
    val title = groupTitle(group)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClickLabel = stringResource(MR.strings.manage_group_toggle, title), onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            title,
            style = MaterialTheme.typography.titleSmall,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Text(
            group.total.toString(),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Icon(
            MaterialSymbols.Rounded.ChevronRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(20.dp).rotate(if (group.collapsed) 0f else 90f),
        )
    }
}
