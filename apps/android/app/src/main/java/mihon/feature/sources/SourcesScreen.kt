package mihon.feature.sources

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.BuildConfig
import eu.kanade.tachiyomi.ui.browse.migration.sources.migrateSourceTab
import eu.kanade.tachiyomi.util.system.LocaleHelper
import eu.kanade.tachiyomi.util.system.openInBrowser
import kotlinx.coroutines.flow.map
import mihon.app.di.appGraph
import mihon.feature.account.setup.setupLine
import mihon.feature.managesources.ExtensionsScreen
import mihon.feature.managesources.ExtensionsTab
import mihon.feature.managesources.ManageSourcesScreen
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.RemovalPlan
import mihon.feature.managesources.RemoveDialog
import mihon.feature.managesources.SelectionBar
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.SourcesSection
import mihon.feature.sourcehealth.SourceHealthScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.MoreVert
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.LocalIsTv
import cafe.adriel.voyager.core.screen.Screen as VoyagerScreen

/** Folded lists show this many rows before "Show all". */
private const val FOLD_ABOVE = 8
private const val FOLDED_ROWS = 5

/** Sources: one page for repos, extensions, add-ons, plugins and servers of every kind (`docs/sources-page.md`). */
class SourcesScreen(
    private val initialKind: SourceKind = SourceKind.ALL,
    private val link: String? = null,
    /** Debug builds: adds a pasted repo without installing anything, so a screenshot run needs no taps. */
    private val debugAddOnly: Boolean = false,
) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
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
        val account = remember { context.appGraph.yorinAccount }
        val setup by account.setup.collectAsStateWithLifecycle()

        var kind by rememberSaveable { mutableStateOf(initialKind) }
        var query by rememberSaveable { mutableStateOf("") }
        var opened by remember { mutableStateOf<ManagedItem?>(null) }
        var removing by remember { mutableStateOf<RemovalPlan?>(null) }
        var showAll by rememberSaveable { mutableStateOf(false) }
        var menu by remember { mutableStateOf(false) }
        val selecting = managed.selection != null

        LaunchedEffect(link) { link?.let(vm::open) }
        LaunchedEffect(adding) {
            val repo = adding as? AddState.Repo
            if (BuildConfig.DEBUG && debugAddOnly && repo != null && !repo.busy) vm.addRepo(emptyList())
        }

        val offeredBy = remember(data.available) { data.available.groupingBy { it.repoUrl }.eachCount() }
        val page = remember(managed.items, kind, query, data.updates, status, offeredBy) {
            SourcesPageBuilder.build(managed.items, kind, query, data.updates, status, offeredBy)
        }
        val more = remember(data.available, kind, languages, query) {
            val inKind = data.available.filter { kind == SourceKind.ALL || it.kind == kind }
                .filter { query.isBlank() || it.name.contains(query.trim(), ignoreCase = true) }
            SourceGrouping.group(inKind, languages)
        }
        val moreRows = remember(more) { more.sections.filter { it.open }.flatMap { it.sources }.take(FOLDED_ROWS) }
        val empty = managed.items.isEmpty()
        val allLanguages = remember(data.available) { data.available.map { it.lang }.distinct().sorted() }

        Scaffold(
            topBar = {
                AppBar(
                    title = stringResource(MR.strings.src_title),
                    subtitle = summary(page),
                    navigateUp = navigator::pop,
                    actions = {
                        TextButton(onClick = { if (selecting) manage.endSelection() else vm.open("") }) {
                            Text(stringResource(if (selecting) MR.strings.action_cancel else MR.strings.src_add_title))
                        }
                        Box {
                            IconButton(onClick = { menu = true }) {
                                Icon(MaterialSymbols.Rounded.MoreVert, contentDescription = null)
                            }
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                MenuItem(MR.strings.src_menu_select) {
                                    menu = false
                                    manage.startSelection()
                                }
                                MenuItem(MR.strings.src_menu_migration) {
                                    menu = false
                                    navigator.push(MigrationScreen())
                                }
                                MenuItem(MR.strings.src_menu_extensions) {
                                    menu = false
                                    navigator.push(ExtensionsScreen(ExtensionsTab.ALL))
                                }
                                MenuItem(MR.strings.src_menu_repositories) {
                                    menu = false
                                    navigator.push(ManageSourcesScreen(kind.mode ?: MediaMode.MANGA))
                                }
                                MenuItem(MR.strings.src_menu_media_hub) {
                                    menu = false
                                    navigator.push(MediaExtensionsScreen())
                                }
                                MenuItem(MR.strings.src_menu_health) {
                                    menu = false
                                    navigator.push(SourceHealthScreen())
                                }
                            }
                        }
                    },
                )
            },
            bottomBar = {
                if (selecting) {
                    SelectionBar(
                        count = managed.selected.size,
                        onSelectAll = { manage.selectAll(page.installed.map { it.item }) },
                        onRemove = { removing = manage.plan(managed.selected) },
                    )
                }
            },
            snackbarHost = { SnackbarHost(manage.snackbar) },
        ) { padding ->
            if (!managed.loaded) {
                LoadingScreen()
                return@Scaffold
            }
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(bottom = 32.dp)) {
                item(key = "search") {
                    SearchBar(
                        query = query,
                        onQuery = { query = it },
                        onOpen = { vm.open(it) },
                    )
                }
                item(key = "chips") { KindChips(kind, managed.items, onSelect = { kind = it }) }
                if (empty && query.isBlank()) {
                    item(key = "empty") {
                        SourcesEmpty(
                            sources = setup.total,
                            signedIn = account.state.value.signedIn,
                            onCopy = account::openSetupSheet,
                            onPaste = { pasteFrom(context)?.let(vm::open) ?: vm.open("") },
                            onFind = { context.openInBrowser("https://yorin.app/sources") },
                        )
                    }
                    return@LazyColumn
                }
                if (setup.enabled && setup.result != null && query.isBlank()) {
                    item(key = "account") {
                        GroupedCardRow(
                            title = stringResource(MR.strings.src_from_account),
                            subtitle = setupLine(setup),
                            onClick = account::openSetupSheet,
                        )
                    }
                }
                if (page.updates.isNotEmpty() && query.isBlank()) {
                    item(key = "updates") {
                        UpdatesBanner(page.updates.size, onUpdateAll = { vm.update() })
                    }
                }
                if (kind.watches && query.isBlank()) {
                    watchSection(kind, managed.items, vm, navigator::push)
                }
                installedSection(
                    page = page,
                    expanded = showAll || query.isNotBlank(),
                    onToggle = { showAll = !showAll },
                    selection = managed.selection,
                    installs = installs,
                    onClick = { row ->
                        if (managed.selection != null) manage.toggleSelected(row.item) else opened = row.item
                    },
                    onAction = { row, action -> handleAction(context, vm, row, action) { opened = row.item } },
                )
                moreSection(
                    rows = moreRows,
                    total = more.total,
                    repoCount = offeredBy.size,
                    languages = languages,
                    allLanguages = allLanguages,
                    loading = data.loading,
                    installs = installs,
                    onGet = { vm.install(listOf(it)) },
                    onBrowseAll = {
                        val url = more.sections.firstOrNull()?.sources?.firstOrNull()?.repoUrl
                        navigator.push(BigRepoScreen(url, kind))
                    },
                    onLanguages = vm::setLanguages,
                )
                reposSection(
                    page = page,
                    onOpen = { row ->
                        val url = SourcesPageBuilder.repoUrl(row.item.ref)
                        if (row.offered >= BIG_REPO) navigator.push(BigRepoScreen(url, kind)) else opened = row.item
                    },
                )
            }
        }

        SourcesAddHost(vm, adding, languages, onServerDone = vm::dismissAdd)
        opened?.let { item ->
            SourceSheet(
                item = item,
                health = SourcesPageBuilder.health(item, data.updates.any { it.rowKey == item.ref.key }, status),
                titles = item.sourceIds.sumOf { titles[it] ?: 0L },
                onDismiss = { opened = null },
                onRemove = {
                    opened = null
                    removing = manage.plan(listOf(item))
                },
                onUpdate = { vm.update(listOf(item.ref.key)) },
                hasUpdate = data.updates.any { it.rowKey == item.ref.key },
                open = { navigator.push(it) },
            )
        }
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

const val BIG_REPO = 400

@Composable
private fun MenuItem(label: dev.icerock.moko.resources.StringResource, onClick: () -> Unit) {
    DropdownMenuItem(text = { Text(stringResource(label)) }, onClick = onClick)
}

private fun pasteFrom(context: Context): String? {
    val clip = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    return clip.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()?.trim()
        ?.takeIf { SourceLinks.looksLikeLink(it) }
}

@Composable
private fun summary(page: SourcesPage): String {
    val count = page.installed.size
    if (count == 0) return stringResource(MR.strings.src_nothing_installed)
    val base = pluralStringResource(MR.plurals.src_installed_count, count, count)
    return when (page.problems) {
        0 -> base
        1 -> "$base · " + stringResource(MR.strings.src_all_working_but, 1)
        else -> "$base · " + stringResource(MR.strings.src_need_a_look, page.problems)
    }
}

@Composable
private fun SearchBar(query: String, onQuery: (String) -> Unit, onOpen: (String) -> Unit) {
    val context = LocalContext.current
    val tv = LocalIsTv.current
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IosSearchField(
                query = query,
                onQueryChange = onQuery,
                placeholder = stringResource(MR.strings.src_search_hint),
                modifier = Modifier.weight(1f),
                onSearch = { if (SourceLinks.looksLikeLink(it)) onOpen(it.trim()) },
            )
            if (!tv) {
                TextButton(onClick = {
                    val pasted = pasteFrom(context)
                    if (pasted != null) onOpen(pasted) else onOpen("")
                }) { Text(stringResource(MR.strings.src_paste)) }
            }
        }
        if (SourceLinks.looksLikeLink(query)) {
            GroupedCardRow(
                title = stringResource(MR.strings.src_add_link),
                subtitle = query.trim(),
                onClick = { onOpen(query.trim()) },
            )
        }
    }
}

@Composable
private fun KindChips(selected: SourceKind, items: List<ManagedItem>, onSelect: (SourceKind) -> Unit) {
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        SourceKind.entries.forEach { kind ->
            val count = items.count { !it.ref.isRepository && (kind == SourceKind.ALL || kind in it.kinds) }
            FilterChip(
                selected = kind == selected,
                onClick = { onSelect(kind) },
                label = { Text(kindLabel(kind) + if (count > 0) " $count" else "") },
            )
        }
    }
}

@Composable
fun kindLabel(kind: SourceKind): String = stringResource(
    when (kind) {
        SourceKind.ALL -> MR.strings.all
        SourceKind.MANGA -> MR.strings.media_mode_manga
        SourceKind.ANIME -> MR.strings.media_mode_anime
        SourceKind.MOVIES_TV -> MR.strings.media_mode_movies_tv
        SourceKind.NOVELS -> MR.strings.media_mode_novels
        SourceKind.BOOKS -> MR.strings.src_kind_books
    },
)

@Composable
fun GroupedCardRow(title: String, subtitle: String?, onClick: () -> Unit) {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(MaterialTheme.colorScheme.card)
                .focusRing()
                .clickable(onClick = onClick)
                .padding(horizontal = 16.dp, vertical = 12.dp),
        ) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            if (subtitle != null) {
                Text(
                    subtitle,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun UpdatesBanner(count: Int, onUpdateAll: () -> Unit) {
    Row(
        Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(MaterialTheme.colorScheme.card)
            .padding(start = 16.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            pluralStringResource(MR.plurals.src_updates_banner, count, count),
            Modifier.weight(1f).padding(vertical = 10.dp),
        )
        TextButton(onClick = onUpdateAll) { Text(stringResource(MR.strings.ext_update_all)) }
    }
}

private fun handleAction(
    context: Context,
    vm: SourcesViewModel,
    row: InstalledRow,
    action: HealthAction,
    open: () -> Unit,
) {
    when (action) {
        HealthAction.UPDATE -> vm.update(listOf(row.item.ref.key))
        HealthAction.OPEN_SITE -> row.item.siteUrl?.let(context::openInBrowser)
        else -> open()
    }
}

private fun LazyListScope.installedSection(
    page: SourcesPage,
    expanded: Boolean,
    onToggle: () -> Unit,
    selection: Set<String>?,
    installs: Map<String, InstallStep>,
    onClick: (InstalledRow) -> Unit,
    onAction: (InstalledRow, HealthAction) -> Unit,
) {
    if (page.installed.isEmpty()) return
    val folded = !expanded && page.installed.size > FOLD_ABOVE
    val rows = if (folded) page.installed.take(FOLDED_ROWS) else page.installed
    item(key = "installed-header") {
        GroupedSectionHeader(stringResource(MR.strings.src_installed_section) + " · ${page.installed.size}")
    }
    itemsIndexedStable(rows, key = { "i-" + it.item.ref.key }) { index, row ->
        GroupedItem(index, rows.size + if (page.installed.size > FOLD_ABOVE) 1 else 0) {
            InstalledSourceRow(
                row = row,
                selected = selection?.contains(row.item.ref.key),
                updating = installs[row.item.ref.key] == InstallStep.WORKING,
                onClick = { onClick(row) },
                onAction = { onAction(row, it) },
            )
        }
    }
    if (page.installed.size > FOLD_ABOVE) {
        item(key = "installed-fold") {
            GroupedItem(rows.size, rows.size + 1) {
                Text(
                    if (folded) {
                        stringResource(MR.strings.src_show_all, page.installed.size)
                    } else {
                        stringResource(MR.strings.src_show_less)
                    },
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.fillMaxWidth().focusRing().clickable(onClick = onToggle).padding(16.dp, 13.dp),
                )
            }
        }
    }
}

private fun <T> LazyListScope.itemsIndexedStable(
    list: List<T>,
    key: (T) -> Any,
    content: @Composable (Int, T) -> Unit,
) {
    itemsIndexed(list, key = { _, row -> key(row) }) { index, row -> content(index, row) }
}

private fun LazyListScope.moreSection(
    rows: List<AvailableSource>,
    total: Int,
    repoCount: Int,
    languages: List<String>,
    allLanguages: List<String>,
    loading: Boolean,
    installs: Map<String, InstallStep>,
    onGet: (AvailableSource) -> Unit,
    onBrowseAll: () -> Unit,
    onLanguages: (Set<String>) -> Unit,
) {
    item(key = "more-header") {
        val context = LocalContext.current
        var menu by remember { mutableStateOf(false) }
        Box {
            GroupedSectionHeader(
                title = stringResource(MR.strings.src_get_more),
                trailing = {
                    Text(
                        languages.joinToString(", ") {
                            LocaleHelper.getSourceDisplayName(it, context)
                        }.ifBlank { stringResource(MR.strings.src_languages_none) } +
                            " ▾",
                        color = MaterialTheme.colorScheme.primary,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.clickable { menu = true },
                    )
                },
            )
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, modifier = Modifier.padding(0.dp)) {
                (allLanguages + languages).distinct().sorted().forEach { lang ->
                    DropdownMenuItem(
                        text = {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(lang in languages, onCheckedChange = null)
                                Text(LocaleHelper.getSourceDisplayName(lang, context), Modifier.padding(start = 8.dp))
                            }
                        },
                        onClick = {
                            val own = languages.toSet()
                            onLanguages(if (lang in own) own - lang else own + lang)
                        },
                    )
                }
            }
        }
    }
    if (rows.isEmpty()) {
        item(key = "more-empty") {
            Text(
                stringResource(if (loading) MR.strings.src_loading_repos else MR.strings.src_no_available),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 32.dp, vertical = 6.dp),
            )
        }
        return
    }
    val count = rows.size + 1
    itemsIndexedStable(rows, key = { "a-" + it.id }) { index, source ->
        GroupedItem(index, count) {
            AvailableSourceRow(source, installs[source.id], onGet = { onGet(source) })
        }
    }
    item(key = "more-all") {
        GroupedItem(rows.size, count) {
            Text(
                if (repoCount == 1) {
                    stringResource(MR.strings.src_browse_all_one, total)
                } else {
                    stringResource(MR.strings.src_browse_all, total, repoCount)
                },
                color = MaterialTheme.colorScheme.primary,
                modifier = Modifier.fillMaxWidth().focusRing().clickable(onClick = onBrowseAll).padding(16.dp, 13.dp),
            )
        }
    }
}

private fun LazyListScope.reposSection(page: SourcesPage, onOpen: (RepoRow) -> Unit) {
    if (page.repos.isEmpty()) return
    item(key = "repos-header") { GroupedSectionHeader(stringResource(MR.strings.src_where_from)) }
    itemsIndexedStable(page.repos, key = { "r-" + it.item.ref.key }) { index, row ->
        GroupedItem(index, page.repos.size) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .focusRing()
                    .clickable { onOpen(row) }
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                mihon.feature.managesources.ItemIcon(row.item, 36.dp)
                Column(Modifier.weight(1f)) {
                    Text(row.item.title, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    Text(
                        row.item.subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                    )
                }
                Text(
                    "${row.installed}/${row.offered}".takeIf { row.offered > 0 } ?: "${row.installed}",
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodySmall,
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
