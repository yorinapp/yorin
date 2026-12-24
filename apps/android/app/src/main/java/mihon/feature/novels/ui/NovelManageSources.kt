package mihon.feature.novels.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import mihon.feature.novels.runtime.InstalledNovelPlugin
import mihon.feature.novels.runtime.NovelRepoEntry
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Delete
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.Settings
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.IosTextField
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors

/**
 * Manage sources in Novels mode: repositories, installed plugins with updates and the catalog by language. [embedded]:
 * as a tab of the Extensions page, without its own bar.
 */
@Composable
fun NovelManageSources(embedded: Boolean = false) {
    val navigator = LocalNavigator.currentOrThrow
    val viewModel = metroViewModel<NovelSourcesViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var addingRepo by rememberSaveable { mutableStateOf(false) }
    var removing by remember { mutableStateOf<InstalledNovelPlugin?>(null) }
    // The check being passed: kept across the web view (this screen leaves composition while it is open), and the
    // plugin whose install it stopped, to install again when it closes.
    var passing by rememberSaveable { mutableStateOf(false) }
    var passingPlugin by rememberSaveable { mutableStateOf<String?>(null) }
    // An event effect, not a resume effect: setting the flag must not fire it before the web view opens.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (passing) {
            passing = false
            val pending = passingPlugin?.let { id -> state.catalog.firstOrNull { it.pluginId == id } }
            passingPlugin = null
            if (pending != null) viewModel.install(pending) else viewModel.loadCatalog()
        }
    }
    val passCheck = { url: String, pluginId: String? ->
        passingPlugin = pluginId
        passing = true
        navigator.push(WebViewScreen(url, url.hostOf()))
    }
    val passLabel = stringResource(MR.strings.novels_pass_check)

    LifecycleResumeEffect(Unit) {
        viewModel.reload()
        onPauseOrDispose {}
    }
    LaunchedEffect(state.repos.size) {
        if (state.repos.isNotEmpty() && state.catalog.isEmpty()) viewModel.loadCatalog()
    }
    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                is NovelSourcesViewModel.Event.Message ->
                    if (event.text.isNotBlank()) snackbar.showSnackbar(event.text)
                is NovelSourcesViewModel.Event.Check -> {
                    val result = snackbar.showSnackbar(
                        event.text,
                        actionLabel = passLabel,
                        duration = SnackbarDuration.Long,
                    )
                    if (result == SnackbarResult.ActionPerformed) passCheck(event.url, event.pluginId)
                }
            }
        }
    }

    val query = state.query.trim()
    val catalog = remember(state.catalog, state.query) {
        state.catalog.filter { query.isEmpty() || it.name.contains(query, true) || it.lang.contains(query, true) }
    }
    val installedIds = remember(state.installed, state.broken) {
        (state.installed + state.broken).map { it.pluginId }.toSet()
    }

    var segment by rememberSaveable { mutableIntStateOf(0) }
    val noSources = state.repos.isEmpty() && state.installed.isEmpty() && state.broken.isEmpty()

    @Composable
    fun Body(padding: PaddingValues) {
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(top = padding.calculateTopPadding(), bottom = 24.dp),
        ) {
            if (noSources) {
                item(key = "empty") { NoSources(onAdd = { addingRepo = true }) }
                return@LazyColumn
            }
            item(key = "segments") {
                SegmentedPicker(
                    options = listOf(
                        "${stringResource(MR.strings.novels_installed)} ${state.installed.size + state.broken.size}",
                        "${stringResource(MR.strings.novels_available)} ${state.catalog.size}",
                        "${stringResource(MR.strings.novels_repos)} ${state.repos.size}",
                    ),
                    selectedIndex = segment,
                    onSelect = { segment = it },
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
            }
            when (segment) {
                0 -> {
                    if (state.updates.isNotEmpty()) {
                        item(key = "updates") {
                            UpdatesBanner(state.updates.size, onUpdateAll = viewModel::updateAll)
                        }
                    }
                    item(key = "installed") {
                        GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
                            state.broken.forEach { plugin ->
                                SourceRow(
                                    name = plugin.name,
                                    iconUrl = plugin.iconUrl,
                                    badge = null,
                                    meta = stringResource(MR.strings.novels_plugin_broken),
                                    metaError = true,
                                    busy = plugin.pluginId in state.busy,
                                    onClick = null,
                                    trailing = {
                                        IconButton(
                                            onClick = {
                                                state.catalog.firstOrNull { it.pluginId == plugin.pluginId }
                                                    ?.let(viewModel::install) ?: run { removing = plugin }
                                            },
                                            modifier = Modifier.size(48.dp),
                                        ) {
                                            Icon(
                                                MaterialSymbols.Rounded.Refresh,
                                                stringResource(MR.strings.novels_reinstall),
                                            )
                                        }
                                        IconButton(onClick = { removing = plugin }, modifier = Modifier.size(48.dp)) {
                                            Icon(
                                                MaterialSymbols.Rounded.Delete,
                                                stringResource(MR.strings.action_remove),
                                            )
                                        }
                                    },
                                )
                                GroupedDivider()
                            }
                            state.installed.forEachIndexed { index, plugin ->
                                if (index > 0) GroupedDivider()
                                val update = state.updates[plugin.pluginId]
                                SourceRow(
                                    name = plugin.name,
                                    iconUrl = plugin.iconUrl,
                                    badge = stringResource(
                                        if (plugin.sourceId in state.bookFiles) {
                                            MR.strings.novels_badge_book_files
                                        } else {
                                            MR.strings.novels_badge_web_novels
                                        },
                                    ),
                                    meta = listOf(plugin.lang, plugin.version, plugin.site.hostOf())
                                        .filter { it.isNotBlank() }.joinToString(" · "),
                                    busy = plugin.pluginId in state.busy,
                                    onClick = { navigator.push(NovelSourceScreen(plugin.sourceId)) },
                                    trailing = {
                                        if (update != null) {
                                            TextButton(onClick = { viewModel.install(update) }) {
                                                Text(stringResource(MR.strings.novels_update_to, update.version))
                                            }
                                        }
                                        IconButton(
                                            onClick = { navigator.push(NovelPluginSettingsScreen(plugin.sourceId)) },
                                            modifier = Modifier.size(48.dp),
                                        ) {
                                            Icon(
                                                MaterialSymbols.Rounded.Settings,
                                                stringResource(MR.strings.action_settings),
                                            )
                                        }
                                    },
                                )
                            }
                        }
                    }
                }
                1 -> {
                    item(key = "search") {
                        IosSearchField(
                            query = state.query,
                            onQueryChange = viewModel::search,
                            placeholder = stringResource(MR.strings.action_search),
                            modifier = Modifier.padding(top = 4.dp),
                        )
                    }
                    if (catalog.isEmpty() && !state.catalogLoading) {
                        item(key = "noCatalog") {
                            Text(
                                text = stringResource(MR.strings.no_results_found),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(horizontal = 32.dp, vertical = 12.dp),
                            )
                        }
                    }
                    catalog.groupBy { it.lang.ifBlank { "-" } }.toSortedMap().forEach { (language, entries) ->
                        item(key = "lang-$language") {
                            GroupedSection(header = language, modifier = Modifier.padding(top = 8.dp)) {
                                entries.sortedBy { it.name.lowercase() }.forEachIndexed { index, entry ->
                                    if (index > 0) GroupedDivider()
                                    val installed = entry.pluginId in installedIds
                                    SourceRow(
                                        name = entry.name,
                                        iconUrl = entry.iconUrl,
                                        badge = null,
                                        meta = listOf(entry.version, entry.site.hostOf())
                                            .filter { it.isNotBlank() }.joinToString(" · "),
                                        busy = entry.pluginId in state.busy,
                                        onClick = null,
                                        trailing = {
                                            if (installed) {
                                                Icon(
                                                    MaterialSymbols.Rounded.Check,
                                                    stringResource(MR.strings.novels_installed),
                                                    tint = IosColors.Green,
                                                    modifier = Modifier.padding(end = 12.dp),
                                                )
                                            } else {
                                                FilledTonalButton(
                                                    onClick = { viewModel.install(entry) },
                                                    modifier = Modifier.heightIn(min = 48.dp),
                                                ) { Text(stringResource(MR.strings.novels_get)) }
                                            }
                                        },
                                    )
                                }
                            }
                        }
                    }
                }
                else -> item(key = "repos") {
                    GroupedSection(
                        header = stringResource(MR.strings.novels_repositories),
                        footer = stringResource(MR.strings.novels_repos_footer),
                    ) {
                        state.repos.forEachIndexed { index, repo ->
                            if (index > 0) GroupedDivider()
                            val installed = state.installed.count { it.repository == repo.url }
                            val more = (state.catalog.count { it.repository == repo.url } - installed).coerceAtLeast(0)
                            GroupedRow(
                                title = repo.name,
                                subtitle = state.failures[repo.url] ?: listOf(
                                    repo.url.hostOf(),
                                    stringResource(MR.strings.novels_repo_installed_count, installed),
                                    stringResource(MR.strings.novels_repo_more_count, more),
                                ).joinToString(" · "),
                                chevron = false,
                                icon = MaterialSymbols.Rounded.Book,
                                iconColor = if (repo.url in state.failures) IosColors.Red else novelAccentText(),
                                trailing = {
                                    state.checks[repo.url]?.let { check ->
                                        TextButton(onClick = { passCheck(check, null) }) { Text(passLabel) }
                                    }
                                    IconButton(
                                        onClick = { viewModel.removeRepository(repo.url) },
                                        modifier = Modifier.size(48.dp),
                                    ) {
                                        Icon(
                                            MaterialSymbols.Rounded.Delete,
                                            stringResource(MR.strings.novels_remove_repository, repo.name),
                                        )
                                    }
                                },
                            )
                        }
                        if (state.repos.isNotEmpty()) GroupedDivider()
                        GroupedRow(
                            title = stringResource(MR.strings.novels_add_repo),
                            icon = MaterialSymbols.Rounded.Add,
                            iconColor = novelAccentText(),
                            chevron = false,
                            onClick = { addingRepo = true },
                        )
                    }
                }
            }
        }
    }

    if (embedded) {
        Box(Modifier.fillMaxSize()) {
            Body(PaddingValues())
            SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter))
        }
    } else {
        Scaffold(
            topBar = {
                AppBar(
                    title = stringResource(MR.strings.manage_sources),
                    navigateUp = navigator::pop,
                    actions = {
                        if (state.catalogLoading) {
                            CircularProgressIndicator(
                                Modifier.size(20.dp).align(Alignment.CenterVertically),
                                strokeWidth = 2.dp,
                            )
                        } else {
                            IconButton(onClick = viewModel::loadCatalog) {
                                Icon(MaterialSymbols.Rounded.Refresh, stringResource(MR.strings.action_retry))
                            }
                        }
                    },
                )
            },
            snackbarHost = { SnackbarHost(snackbar) },
        ) { padding -> Body(padding) }
    }

    if (addingRepo) {
        AddRepositoryDialog(
            onDismiss = { addingRepo = false },
            onAdd = { url -> viewModel.addRepository(url) { addingRepo = false } },
        )
    }
    removing?.let { plugin ->
        AlertDialog(
            isDestructive = true,
            onDismissRequest = { removing = null },
            title = { Text(stringResource(MR.strings.novels_uninstall_title, plugin.name)) },
            text = { Text(stringResource(MR.strings.novels_uninstall_text)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        viewModel.uninstall(plugin)
                        removing = null
                    },
                ) { Text(stringResource(MR.strings.action_remove)) }
            },
            dismissButton = {
                TextButton(onClick = { removing = null }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}

private fun String.hostOf(): String = substringAfter("://").substringBefore('/')

/** A source's row: its icon (or a monogram), name, kind badge, meta line and the [trailing] buttons. */
@Composable
private fun SourceRow(
    name: String,
    iconUrl: String?,
    badge: String?,
    meta: String,
    busy: Boolean,
    onClick: (() -> Unit)?,
    trailing: @Composable () -> Unit,
    metaError: Boolean = false,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .heightIn(min = 64.dp)
            .padding(start = 16.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(novelAccentText().copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            Text(name.take(1).uppercase(), style = MaterialTheme.typography.titleMedium, color = novelAccentText())
            if (!iconUrl.isNullOrBlank()) {
                AsyncImage(model = iconUrl, contentDescription = null, modifier = Modifier.matchParentSize())
            }
        }
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(name, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (badge != null) {
                    Text(
                        badge,
                        style = MaterialTheme.typography.labelSmall,
                        color = novelAccentText(),
                        maxLines = 1,
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(novelAccentText().copy(alpha = 0.14f))
                            .padding(horizontal = 8.dp, vertical = 2.dp),
                    )
                }
            }
            Text(
                meta,
                style = MaterialTheme.typography.bodySmall,
                color = if (metaError) IosColors.Red else MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (busy) {
            CircularProgressIndicator(Modifier.padding(end = 12.dp).size(20.dp), strokeWidth = 2.dp)
        } else {
            trailing()
        }
    }
}

@Composable
private fun UpdatesBanner(count: Int, onUpdateAll: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(IosColors.Green.copy(alpha = 0.14f))
            .padding(start = 16.dp, end = 8.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            pluralStringResource(MR.plurals.novels_sources_have_updates, count, count),
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.weight(1f),
        )
        TextButton(onClick = onUpdateAll) { Text(stringResource(MR.strings.novels_update_all_short)) }
    }
}

/** No repository and no source: what sources are, and the one thing to do. */
@Composable
private fun NoSources(onAdd: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            stringResource(MR.strings.novels_empty_title),
            style = MaterialTheme.typography.titleMedium,
            textAlign = TextAlign.Center,
        )
        Text(
            stringResource(MR.strings.novels_empty_text),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        Button(onClick = onAdd, modifier = Modifier.heightIn(min = 48.dp)) {
            Text(stringResource(MR.strings.novels_empty_add))
        }
    }
}

@Composable
private fun AddRepositoryDialog(onDismiss: () -> Unit, onAdd: (String) -> Unit) {
    var url by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(MR.strings.novels_add_repo)) },
        text = {
            Column {
                IosTextField(
                    value = url,
                    onValueChange = { url = it },
                    label = { Text(stringResource(MR.strings.novels_repo_url)) },
                    singleLine = true,
                    modifier = Modifier.heightIn(min = 56.dp),
                )
                Text(
                    text = stringResource(MR.strings.novels_repo_footer),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 8.dp),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { onAdd(url) }, enabled = url.isNotBlank()) {
                Text(stringResource(MR.strings.action_add))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) } },
    )
}
