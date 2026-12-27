package mihon.feature.sources

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.browse.extension.ExtensionFilterScreen
import eu.kanade.tachiyomi.ui.browse.migration.sources.migrateSourceTab
import eu.kanade.tachiyomi.util.system.LocaleHelper
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import mihon.app.AppBuildConfig
import mihon.app.di.appGraph
import mihon.feature.account.setup.setupLine
import mihon.feature.managesources.ExtensionsScreen
import mihon.feature.managesources.ExtensionsTab
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManageSourcesScreen
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.managesources.RemovalPlan
import mihon.feature.managesources.RemoveDialog
import mihon.feature.media.cloudstream.CloudStreamAddonSync
import mihon.feature.media.cloudstream.CloudStreamState
import mihon.feature.media.cloudstream.ui.CloudStreamBadge
import mihon.feature.media.cloudstream.ui.CloudStreamBanner
import mihon.feature.media.cloudstream.ui.CloudStreamRepoScreen
import mihon.feature.media.cloudstream.ui.CloudStreamUpdateGate
import mihon.feature.media.stremio.ui.StremioAddonScreen
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.label
import mihon.feature.sourcehealth.SourceHealthScreen
import mihon.feature.sources.browse.RepoProgress
import mihon.feature.sources.browse.SourcesSettingsPlanner
import mihon.feature.sources.browse.rememberModesOn
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.MoreVert
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.focusRing
import tachiyomi.presentation.core.util.tvFocusKey
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.navigation.LocalAppNavigator

/**
 * Settings › Sources: one section per type that is on, with its repositories, servers and add-ons, then what holds for
 * every type (`docs/design/browse-sources`). [initialKind] scrolls to that type's section.
 */
class SourcesScreen(
    private val initialKind: SourceKind = SourceKind.ALL,
    private val link: String? = null,
    private val query: String = "",
    /** Debug builds: adds a pasted repo without installing anything, so a screenshot run needs no taps. */
    private val debugAddOnly: Boolean = false,
) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = LocalAppNavigator.current
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val manage = metroViewModel<ManageSourcesViewModel>()
        val vm = metroViewModel<SourcesViewModel>()
        val managed by manage.state.collectAsStateWithLifecycle()
        val data by vm.state.collectAsStateWithLifecycle()
        val adding by vm.addState.collectAsStateWithLifecycle()
        val installs by vm.installs.collectAsStateWithLifecycle()
        val languages by vm.languages.collectAsStateWithLifecycle()
        val titles by manage.libraryTitles.collectAsStateWithLifecycle()
        val monitor = remember { context.appGraph.sourceHealthMonitor }
        val status by remember { monitor.records.map { monitor.snapshot() } }.collectAsStateWithLifecycle(emptyMap())
        val problems by remember { monitor.problemCount() }.collectAsStateWithLifecycle(0)
        val account = remember { context.appGraph.yorinAccount }
        val setup by account.setup.collectAsStateWithLifecycle()
        val addons by context.appGraph.stremioAddonManager.addons.collectAsStateWithLifecycle()
        val cloud by context.appGraph.cloudStreamCompanion.state.collectAsStateWithLifecycle()
        val modes = rememberModesOn()

        var search by rememberSaveable { mutableStateOf(query) }
        var opened by remember { mutableStateOf<ManagedItem?>(null) }
        var updateGate by remember { mutableStateOf(false) }
        if (updateGate && cloud.updateRequired) CloudStreamUpdateGate(onLeave = { updateGate = false })
        var removing by remember { mutableStateOf<RemovalPlan?>(null) }
        var uninstalling by remember { mutableStateOf<ManagedItem?>(null) }
        var menu by remember { mutableStateOf(false) }
        val listState = rememberLazyListState()

        LaunchedEffect(link) { link?.let(vm::open) }
        LaunchedEffect(adding) {
            val repo = adding as? AddState.Repo
            if (AppBuildConfig.debug && debugAddOnly && repo != null && !repo.busy) vm.addRepo(emptyList())
        }

        val sections = remember(modes) { SourcesSettingsPlanner.sections(modes) }
        val page = remember(managed.items, search, data.updates, status) {
            SourcesPageBuilder.build(managed.items, SourceKind.ALL, search, data.updates, status, emptyMap())
        }
        val searching = search.isNotBlank()
        val updateNames = remember(data.updates) { data.updates.map { it.name } }
        val leading = 2 + if (updateNames.isNotEmpty() && !searching) 1 else 0

        LaunchedEffect(initialKind, managed.loaded) {
            val mode = initialKind.mode ?: return@LaunchedEffect
            val at = sections.indexOf(mode)
            if (managed.loaded && at >= 0 && query.isBlank()) listState.scrollToItem(leading + at)
        }

        Scaffold(
            topBar = {
                AppBar(
                    title = stringResource(MR.strings.src_title),
                    subtitle = stringResource(MR.strings.ms_subtitle),
                    navigateUp = { if (navigator.canPop) navigator.pop() else appNavigator?.pop() },
                    actions = {
                        IconButton(onClick = { vm.open("") }) {
                            Icon(
                                MaterialSymbols.Rounded.Add,
                                contentDescription = stringResource(MR.strings.src_add_title),
                            )
                        }
                        Box {
                            IconButton(onClick = { menu = true }) {
                                Icon(MaterialSymbols.Rounded.MoreVert, contentDescription = null)
                            }
                            YorinDropdownMenu(
                                expanded = menu,
                                onDismissRequest = { menu = false },
                            ) {
                                MenuItem(MR.strings.src_menu_extensions) {
                                    menu = false
                                    navigator.push(ExtensionsScreen(ExtensionsTab.ALL))
                                }
                                MenuItem(MR.strings.src_menu_repositories) {
                                    menu = false
                                    navigator.push(ManageSourcesScreen(initialKind.mode ?: MediaMode.MANGA))
                                }
                            }
                        }
                    },
                )
            },
            snackbarHost = { SnackbarHost(manage.snackbar) },
        ) { padding ->
            if (!managed.loaded) {
                LoadingScreen()
                return@Scaffold
            }
            LazyColumn(
                Modifier.fillMaxSize().padding(padding),
                state = listState,
                contentPadding = PaddingValues(bottom = 32.dp),
            ) {
                item(key = "search") {
                    IosSearchField(
                        query = search,
                        onQueryChange = { search = it },
                        placeholder = stringResource(MR.strings.ms_search_hint),
                        onSearch = { if (SourceLinks.looksLikeLink(it)) vm.open(it.trim()) },
                    )
                }
                item(key = "chips") {
                    Row(
                        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())
                            .padding(horizontal = 16.dp, vertical = 4.dp)
                            .tvRow(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        sections.forEachIndexed { index, mode ->
                            FilterPill(
                                selected = false,
                                onClick = {
                                    search = ""
                                    scope.launch { listState.animateScrollToItem(leading + index) }
                                },
                                label = { Text(mode.label()) },
                            )
                        }
                    }
                }
                if (updateNames.isNotEmpty() && !searching) {
                    item(key = "updates") { UpdatesStrip(updateNames, onUpdateAll = { vm.update() }) }
                }
                if (searching) {
                    item(key = "results") {
                        Results(
                            page = page,
                            installs = installs,
                            onRepo = { row ->
                                val url = SourcesPageBuilder.repoUrl(row.item.ref)
                                if (row.item.ref is ManagedRef.CloudStreamRepo && url != null) {
                                    navigator.push(CloudStreamRepoScreen(url))
                                } else {
                                    navigator.push(BigRepoScreen(url, row.item.kinds.firstOrNull() ?: SourceKind.ALL))
                                }
                            },
                            onOpen = { opened = it.item },
                            onUninstall = { uninstalling = it },
                            onAction = { row, action ->
                                when (action) {
                                    HealthAction.UPDATE -> vm.update(listOf(row.item.ref.key))
                                    else -> opened = row.item
                                }
                            },
                        )
                    }
                } else {
                    sections.forEach { mode ->
                        item(key = "type-${mode.name}") {
                            TypeSection(
                                mode = mode,
                                items = managed.items,
                                available = data.available,
                                updates = data.updates,
                                addons = addons.orEmpty().associateBy { it.key },
                                cloud = cloud,
                                onInstallCloud = {
                                    scope.launch { context.appGraph.cloudStreamCompanion.installCompanion() }
                                },
                                onRepo = { item ->
                                    val url = SourcesPageBuilder.repoUrl(item.ref)
                                    if (item.ref is ManagedRef.CloudStreamRepo && url != null) {
                                        navigator.push(CloudStreamRepoScreen(url))
                                    } else {
                                        navigator.push(BigRepoScreen(url, SourceKind.of(mode)))
                                    }
                                },
                                onItem = { opened = it },
                                onRemoveServer = { removing = manage.plan(listOf(it)) },
                                onAddon = { key ->
                                    if (cloud.updateRequired && addons.orEmpty().any { it.key == key && it.managed }) {
                                        updateGate = true
                                    } else {
                                        navigator.push(StremioAddonScreen(key))
                                    }
                                },
                                onToggle = { addon, on ->
                                    scope.launch { context.appGraph.stremioAddonManager.setEnabled(addon, on) }
                                },
                                onAdd = { vm.open("") },
                            )
                        }
                    }
                    item(key = "every") {
                        EveryType(
                            languages = languages.joinToString(", ") { LocaleHelper.getSourceDisplayName(it, context) },
                            problems = problems,
                            accountLine = if (setup.enabled && setup.result != null) setupLine(setup) else null,
                            onLanguages = { navigator.push(ExtensionFilterScreen()) },
                            onHealth = { navigator.push(SourceHealthScreen()) },
                            onMigrate = { navigator.push(MigrationScreen()) },
                            onAccount = account::openSetupSheet,
                        )
                    }
                }
            }
        }

        SourcesAddHost(vm, adding, languages, onServerDone = vm::dismissAdd)
        InstallPermissionHost(vm)
        opened?.let { item ->
            SourceSheet(
                item = item,
                health = SourcesPageBuilder.health(item, data.updates.any { it.rowKey == item.ref.key }, status),
                titles = item.sourceIds.sumOf { titles[it] ?: 0L },
                onDismiss = { opened = null },
                onRemove = {
                    opened = null
                    if (item.canUninstall) uninstalling = item else removing = manage.plan(listOf(item))
                },
                onUpdate = { vm.update(listOf(item.ref.key)) },
                hasUpdate = data.updates.any { it.rowKey == item.ref.key },
                open = { navigator.push(it) },
            )
        }
        uninstalling?.let { item -> UninstallDialog(item, manage) { uninstalling = null } }
        removing?.let { plan ->
            RemoveDialog(
                plan = plan,
                titlesBySource = titles,
                onDismiss = { removing = null },
                onConfirm = {
                    manage.remove(plan, it)
                    removing = null
                },
                onMigrate = { id ->
                    removing = null
                    navigator.push(eu.kanade.tachiyomi.ui.browse.migration.manga.MigrateMangaScreen(id))
                },
            )
        }
    }
}

@Composable
private fun MenuItem(label: dev.icerock.moko.resources.StringResource, onClick: () -> Unit) {
    YorinDropdownMenuItem(label = stringResource(label), onClick = onClick)
}

@Composable
private fun Card(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(
        modifier.padding(horizontal = 16.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.card),
    ) { content() }
}

@Composable
private fun UpdatesStrip(names: List<String>, onUpdateAll: () -> Unit) {
    Row(
        Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.card)
            .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row {
            names.take(2).forEachIndexed { index, name ->
                Box(Modifier.offset(x = (-10 * index).dp)) { SourceMono(name, null, 32.dp) }
            }
        }
        Column(Modifier.weight(1f)) {
            Text(
                pluralStringResource(MR.plurals.bs_updates_count, names.size, names.size),
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                names.joinToString(", "),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        TextButton(
            onClick = onUpdateAll,
            modifier = Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
        ) { Text(stringResource(MR.strings.ext_update_all)) }
    }
}

@Composable
private fun Results(
    page: SourcesPage,
    installs: Map<String, InstallStep>,
    onRepo: (RepoRow) -> Unit,
    onOpen: (InstalledRow) -> Unit,
    onAction: (InstalledRow, HealthAction) -> Unit,
    onUninstall: (ManagedItem) -> Unit,
) {
    Column {
        if (page.installed.isNotEmpty()) {
            GroupedSectionHeader(stringResource(MR.strings.src_installed_section) + " · ${page.installed.size}")
            Card {
                page.installed.forEachIndexed { index, row ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 60.dp), 0.5.dp)
                    InstalledSourceRow(
                        row = row,
                        selected = null,
                        updating = installs[row.item.ref.key] == InstallStep.WORKING,
                        onClick = { onOpen(row) },
                        onAction = { onAction(row, it) },
                        onUninstall = row.item.takeIf { it.canUninstall }?.let { item -> { onUninstall(item) } },
                    )
                }
            }
        }
        if (page.repos.isNotEmpty()) {
            GroupedSectionHeader(stringResource(MR.strings.ms_extension_repos))
            Card {
                page.repos.forEachIndexed { index, row ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 60.dp), 0.5.dp)
                    RepoRowView(row.item, RepoProgress(row.installed, row.offered, 0), onClick = { onRepo(row) })
                }
            }
        }
        if (page.installed.isEmpty() && page.repos.isEmpty()) {
            Text(
                stringResource(MR.strings.bs_no_match),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 32.dp, vertical = 12.dp),
            )
        }
    }
}

@Composable
private fun SubHeader(text: String) {
    Text(
        text.uppercase(),
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 4.dp),
    )
}

@Composable
private fun RepoRowView(item: ManagedItem, progress: RepoProgress, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().tvFocusKey(item.ref.key).focusRing().clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        mihon.feature.managesources.ItemIcon(item, 36.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(item.title, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            val counts = if (progress.offered > 0) {
                stringResource(MR.strings.ms_installed_of, progress.installed, progress.offered)
            } else {
                pluralStringResource(MR.plurals.src_installed_count, progress.installed, progress.installed)
            }
            Row {
                Text(
                    counts,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (progress.updates > 0) {
                    Text(
                        " · " + pluralStringResource(MR.plurals.bs_updates_count, progress.updates, progress.updates),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
            if (progress.offered > 0) {
                LinearProgressIndicator(
                    progress = { progress.fraction },
                    modifier = Modifier.fillMaxWidth().padding(top = 2.dp),
                    gapSize = 0.dp,
                    drawStopIndicator = {},
                )
            }
        }
        Icon(MaterialSymbols.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun AddRow(label: String, onClick: () -> Unit) {
    HorizontalDivider(thickness = 0.5.dp, color = MaterialTheme.colorScheme.outlineVariant)
    Row(
        Modifier.fillMaxWidth().focusRing().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(
            MaterialSymbols.Rounded.Add,
            null,
            tint = MaterialTheme.colorScheme.primary,
            modifier = Modifier.size(18.dp),
        )
        Text(label, color = MaterialTheme.colorScheme.primary)
    }
}

@Composable
private fun TypeSection(
    mode: MediaMode,
    items: List<ManagedItem>,
    available: List<AvailableSource>,
    updates: List<SourceUpdate>,
    addons: Map<String, mihon.feature.media.stremio.InstalledAddon>,
    cloud: CloudStreamState,
    onInstallCloud: () -> Unit,
    onRepo: (ManagedItem) -> Unit,
    onItem: (ManagedItem) -> Unit,
    onRemoveServer: (ManagedItem) -> Unit,
    onAddon: (String) -> Unit,
    onToggle: (mihon.feature.media.stremio.InstalledAddon, Boolean) -> Unit,
    onAdd: () -> Unit,
) {
    val kinds = SourcesSettingsPlanner.kindsOf(mode)
    val inType = items.filter { item -> item.kinds.any { it in kinds } }
    val repos = inType.filter {
        it.ref.isRepository && it.ref !is ManagedRef.PluginRepo
    }.sortedBy { it.title.lowercase() }
    val pluginRepos = inType.filter { it.ref is ManagedRef.PluginRepo }
    val servers = inType.filter { it.section == ManageSection.SERVERS }
    val addonRows = inType.filter { it.ref is ManagedRef.StremioAddon }
    val installedCount = inType.count {
        !it.ref.isRepository && it.section == ManageSection.INSTALLED && it.ref !is ManagedRef.StremioAddon
    }
    val summary = listOfNotNull(
        pluralStringResource(MR.plurals.ms_sources_installed, installedCount, installedCount)
            .takeIf { installedCount > 0 },
        pluralStringResource(MR.plurals.ms_addons_count, addonRows.size, addonRows.size)
            .takeIf { addonRows.isNotEmpty() },
    ).joinToString(" · ").ifEmpty { stringResource(MR.strings.ms_nothing_yet) }

    val pausedAddons = addonRows.count { (addons[(it.ref as ManagedRef.StremioAddon).addonKey])?.paused == true }
    Column(Modifier.padding(top = 20.dp)) {
        Row(
            Modifier.padding(horizontal = 32.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier.size(36.dp).clip(RoundedCornerShape(9.dp)).background(typeColor(mode)),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    mode.label().take(1),
                    color = androidx.compose.ui.graphics.Color.White,
                    fontWeight = FontWeight.Bold,
                )
            }
            Column {
                Text(mode.label(), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(
                    summary,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Text(
            stringResource(
                when (mode) {
                    MediaMode.MANGA -> MR.strings.ms_manga_explain
                    MediaMode.ANIME -> MR.strings.ms_anime_explain
                    MediaMode.MOVIES_TV -> MR.strings.ms_movies_explain
                    MediaMode.NOVELS -> MR.strings.ms_books_explain
                },
            ),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 32.dp, vertical = 8.dp),
        )
        if (mode == MediaMode.MOVIES_TV && pausedAddons > 0 && !cloud.installed) {
            CloudStreamBanner(
                paused = pausedAddons,
                install = cloud.companion,
                sizeLabel = mihon.feature.media.cloudstream.addonSizeLabel(cloud.addonBytes),
                onInstall = onInstallCloud,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
            )
        }
        Card {
            if (repos.isNotEmpty()) {
                SubHeader(
                    stringResource(
                        if (mode == MediaMode.NOVELS) MR.strings.ms_plugin_repos else MR.strings.ms_extension_repos,
                    ),
                )
                repos.forEachIndexed { index, repo ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 64.dp), 0.5.dp)
                    if (repo.ref is ManagedRef.CloudStreamRepo) {
                        val known = cloud.repos.firstOrNull { it.url == repo.ref.url }
                        PlainRow(
                            repo,
                            badge = { CloudStreamBadge() },
                            detail = known?.let {
                                stringResource(MR.strings.ms_installed_of, it.installedCount, it.extensions.size)
                            },
                            onClick = { onRepo(repo) },
                        )
                    } else {
                        RepoRowView(
                            repo,
                            SourcesSettingsPlanner.repoProgress(
                                repo,
                                SourcesPageBuilder.repoUrl(repo.ref),
                                mode,
                                available,
                                items,
                                updates,
                            ),
                            onClick = { onRepo(repo) },
                        )
                    }
                }
            }
            if (servers.isNotEmpty()) {
                SubHeader(
                    stringResource(if (mode == MediaMode.NOVELS) MR.strings.ms_catalogs else MR.strings.ms_servers),
                )
                servers.forEachIndexed { index, server ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 64.dp), 0.5.dp)
                    PlainRow(server, onClick = { onItem(server) }, onRemove = { onRemoveServer(server) })
                }
            }
            if (addonRows.isNotEmpty() || pluginRepos.isNotEmpty()) {
                SubHeader(stringResource(MR.strings.ms_addons))
                addonRows.forEachIndexed { index, row ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 64.dp), 0.5.dp)
                    val addon = addons[(row.ref as ManagedRef.StremioAddon).addonKey]
                    val also = SourcesSettingsPlanner.alsoIn(row, mode)
                    val fromCloud = addon?.managed == true
                    PlainRow(
                        row,
                        tag = "STREMIO".takeUnless { fromCloud },
                        badge = if (fromCloud) ({ CloudStreamBadge() }) else null,
                        detail = if (fromCloud) {
                            if (addon?.paused == true) {
                                stringResource(MR.strings.cs_paused)
                            } else {
                                cloud.repos.firstOrNull { repo ->
                                    repo.extensions.any { e ->
                                        e.installed && CloudStreamAddonSync.key(e.internalName) == addon?.key
                                    }
                                }?.name
                            }
                        } else {
                            also?.let {
                                stringResource(
                                    MR.strings.ms_also_in,
                                    MediaMode.entries.first { m ->
                                        m ==
                                            it
                                    }.label(),
                                )
                            }
                        },
                        onClick = { onAddon(addon?.key ?: return@PlainRow) },
                        trailing = addon?.takeUnless { it.paused }?.let {
                            { IosSwitch(checked = it.enabled, onCheckedChange = { on -> onToggle(it, on) }) }
                        },
                    )
                }
                pluginRepos.forEachIndexed { index, row ->
                    if (index > 0 || addonRows.isNotEmpty()) HorizontalDivider(Modifier.padding(start = 64.dp), 0.5.dp)
                    PlainRow(row, tag = "PLUGINS", onClick = { onItem(row) })
                }
            }
            AddRow(
                stringResource(
                    when (mode) {
                        MediaMode.MANGA -> MR.strings.ms_add_repo_server
                        MediaMode.ANIME -> MR.strings.ms_add_repo_addon
                        MediaMode.MOVIES_TV -> MR.strings.ms_add_addon
                        MediaMode.NOVELS -> MR.strings.ms_add_plugins_catalog
                    },
                ),
                onAdd,
            )
        }
    }
}

@Composable
private fun typeColor(mode: MediaMode) = when (mode) {
    MediaMode.MANGA -> IosColors.Blue
    MediaMode.ANIME -> IosColors.Red
    MediaMode.MOVIES_TV -> IosColors.Purple
    MediaMode.NOVELS -> IosColors.Orange
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PlainRow(
    item: ManagedItem,
    onClick: () -> Unit,
    tag: String? = null,
    badge: (@Composable () -> Unit)? = null,
    detail: String? = null,
    trailing: (@Composable () -> Unit)? = null,
    onRemove: (() -> Unit)? = null,
) {
    val haptic = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().tvFocusKey(item.ref.key).focusRing()
            .combinedClickable(
                onClick = onClick,
                onLongClick = onRemove?.let {
                    {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        menu = true
                    }
                },
            )
            .padding(start = 16.dp, end = if (onRemove != null) 4.dp else 16.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        mihon.feature.managesources.ItemIcon(item, 36.dp)
        Column(Modifier.weight(1f)) {
            Text(item.title, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                tag?.let {
                    Text(
                        it,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.clip(RoundedCornerShape(4.dp))
                            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f))
                            .padding(horizontal = 5.dp, vertical = 1.dp),
                    )
                }
                badge?.invoke()
                val line = detail ?: item.subtitle.takeIf { tag == null && badge == null }
                if (line != null) {
                    Text(
                        line,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        if (trailing != null) {
            trailing()
        } else {
            Icon(MaterialSymbols.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (onRemove != null) {
            Box {
                IconButton(onClick = { menu = true }) {
                    Icon(
                        MaterialSymbols.Rounded.MoreVert,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                YorinDropdownMenu(
                    expanded = menu,
                    onDismissRequest = { menu = false },
                ) {
                    DropdownMenuItem(
                        text = { Text(stringResource(MR.strings.jellyfin_remove), color = IosColors.Red) },
                        isDestructive = true,
                        onClick = {
                            menu = false
                            onRemove()
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun EveryType(
    languages: String,
    problems: Int,
    accountLine: String?,
    onLanguages: () -> Unit,
    onHealth: () -> Unit,
    onMigrate: () -> Unit,
    onAccount: () -> Unit,
) {
    Column(Modifier.padding(top = 20.dp)) {
        Text(
            stringResource(MR.strings.ms_for_every_type),
            style = MaterialTheme.typography.titleLarge,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 32.dp, vertical = 8.dp),
        )
        Card {
            tachiyomi.presentation.core.components.GroupedRow(
                title = stringResource(MR.strings.ms_languages_row),
                subtitle = languages.ifBlank { stringResource(MR.strings.src_languages_none) },
                onClick = onLanguages,
            )
            HorizontalDivider(Modifier.padding(start = 16.dp), 0.5.dp)
            tachiyomi.presentation.core.components.GroupedRow(
                title = stringResource(MR.strings.source_health),
                subtitle = if (problems > 0) {
                    pluralStringResource(MR.plurals.source_health_failing, problems, problems)
                } else {
                    null
                },
                onClick = onHealth,
            )
            HorizontalDivider(Modifier.padding(start = 16.dp), 0.5.dp)
            tachiyomi.presentation.core.components.GroupedRow(
                title = stringResource(MR.strings.ms_migrate_titles),
                subtitle = stringResource(MR.strings.ms_migrate_titles_detail),
                onClick = onMigrate,
            )
            if (accountLine != null) {
                HorizontalDivider(Modifier.padding(start = 16.dp), 0.5.dp)
                tachiyomi.presentation.core.components.GroupedRow(
                    title = stringResource(MR.strings.src_from_account),
                    subtitle = accountLine,
                    onClick = onAccount,
                )
            }
        }
    }
}

/** Migration, moved into the page's menu. */
class MigrationScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val tab = migrateSourceTab()
        val snackbar = remember { androidx.compose.material3.SnackbarHostState() }
        Scaffold(
            topBar = { AppBar(title = stringResource(MR.strings.src_menu_migration), navigateUp = navigator::pop) },
            snackbarHost = { SnackbarHost(snackbar) },
        ) { padding -> tab.content(padding, snackbar) }
    }
}
