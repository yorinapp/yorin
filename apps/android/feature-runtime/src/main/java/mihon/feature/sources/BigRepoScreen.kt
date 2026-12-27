package mihon.feature.sources

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.util.system.LocaleHelper
import mihon.app.AppBuildConfig
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.ui.extensions.MediaSourceGroups
import mihon.feature.media.ui.label
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.util.tvFocusOnEnter

/** The key of the installed row an [AvailableSource] stands for, to match it with [SourceUpdate]s. */
private fun AvailableSource.rowKey(): String? = when (val origin = origin) {
    is SourceOrigin.Apk -> ManagedRef.MangaExtension(origin.extension.pkgName).key
    is SourceOrigin.Js -> ManagedRef.JsExtension(origin.info.pkg).key
    is SourceOrigin.Aidoku -> ManagedRef.AidokuExtension(origin.entry.id).key
    is SourceOrigin.Aniyomi -> ManagedRef.AniyomiExtension(origin.extension.pkgName).key
    is SourceOrigin.Media -> ManagedRef.MediaSource(origin.entry.sourceId).key
    is SourceOrigin.Novel -> ManagedRef.NovelPlugin(origin.entry.pluginId).key
    is SourceOrigin.Shosetsu -> ManagedRef.ShosetsuExtension(origin.offer.entry.id.toString()).key
    is SourceOrigin.IReader -> ManagedRef.IReaderExtension(origin.offer.entry.pkg).key
    is SourceOrigin.Seanime -> origin.listing.ref.key
    null -> null
}

@Composable
private fun kindName(kind: SourceKind): String = kind.mode?.label() ?: stringResource(MR.strings.all)

/**
 * A repository's page: its logo, link and kinds, Install all and Update, a kind filter, then what is Installed and
 * Not installed in your languages (`docs/design/browse-sources`). Rows come in lazily, so 4000 sources open at once.
 */
class BigRepoScreen(private val repoUrl: String?, private val kind: SourceKind) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val vm = metroViewModel<SourcesViewModel>()
        val manage = metroViewModel<ManageSourcesViewModel>()
        val data by vm.state.collectAsStateWithLifecycle()
        val managed by manage.state.collectAsStateWithLifecycle()
        val languages by vm.languages.collectAsStateWithLifecycle()
        val installs by vm.installs.collectAsStateWithLifecycle()

        if (AppBuildConfig.debug && repoUrl == DEBUG_REPO) LaunchedEffect(Unit) { vm.seedForDebug(debugRepo()) }

        var query by rememberSaveable { mutableStateOf("") }
        var removing by remember { mutableStateOf(false) }
        var uninstalling by remember { mutableStateOf<mihon.feature.managesources.ManagedItem?>(null) }

        val inRepo = remember(data.available, repoUrl) {
            data.available.filter { repoUrl == null || it.isListedBy(repoUrl) }
        }
        val kinds = remember(inRepo) { inRepo.map { it.kind }.distinct() }
        var filter by rememberSaveable(kinds) { mutableStateOf(kind.takeIf { it in kinds } ?: SourceKind.ALL) }
        val inKind = remember(inRepo, filter) { inRepo.filter { filter == SourceKind.ALL || it.kind == filter } }
        val named =
            remember(inKind, query) { inKind.filter { query.isBlank() || it.name.contains(query.trim(), true) } }
        val grouped = remember(named, languages) { SourceGrouping.group(named, languages, keepInstalled = true) }
        val own = remember(grouped) { grouped.sections.filter { it.open }.flatMap { it.sources } }
        val installed = own.filter { it.installed }
        val notInstalled = own.filterNot { it.installed }
        val updateKeys = remember(data.updates) { data.updates.mapTo(HashSet()) { it.rowKey } }
        val updating = installed.filter { it.rowKey() in updateKeys }
        val primary = grouped.sections.firstOrNull { it.open && it.sources.any { s -> !s.installed } }
        val primaryRows = primary?.sources?.filterNot { it.installed }.orEmpty()
        val repoItem = managed.items.firstOrNull {
            it.ref.isRepository && SourcesPageBuilder.repoUrl(it.ref) == repoUrl
        }
        val name =
            repoItem?.title ?: repoUrl?.let(MediaSourceGroups::repoLabel) ?: stringResource(MR.strings.src_get_more)

        Scaffold(
            topBar = { AppBar(title = name, navigateUp = navigator::pop) },
        ) { padding ->
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(bottom = 24.dp)) {
                item(key = "head") {
                    Row(
                        Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        SourceMono(name, null, 56.dp)
                        Column {
                            Text(name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                            if (repoUrl != null) {
                                Text(
                                    repoUrl,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            Row(
                                Modifier.padding(top = 4.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                kinds.forEach { k ->
                                    Text(
                                        kindName(k) + " " + inRepo.count { it.kind == k },
                                        style = MaterialTheme.typography.labelSmall,
                                        fontWeight = FontWeight.Bold,
                                        color = MaterialTheme.colorScheme.primary,
                                        modifier = Modifier.clip(RoundedCornerShape(4.dp))
                                            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f))
                                            .padding(horizontal = 6.dp, vertical = 2.dp),
                                    )
                                }
                            }
                        }
                    }
                }
                item(key = "actions") {
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        if (primary != null) {
                            Button(onClick = { vm.install(primaryRows) }, modifier = Modifier.weight(1f)) {
                                Text(
                                    stringResource(
                                        MR.strings.repo_install_all,
                                        LocaleHelper.getSourceDisplayName(primary.lang, context),
                                        primaryRows.size,
                                    ),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                        if (updating.isNotEmpty()) {
                            OutlinedButton(
                                onClick = { vm.update(updating.mapNotNull { it.rowKey() }) },
                                modifier = Modifier.weight(1f),
                            ) { Text(pluralStringResource(MR.plurals.repo_update_n, updating.size, updating.size)) }
                        }
                    }
                }
                if (kinds.size > 1) {
                    item(key = "kinds") {
                        val options = listOf(SourceKind.ALL) + kinds
                        SegmentedPicker(
                            options = options.map { kindName(it) },
                            selectedIndex = options.indexOf(filter).coerceAtLeast(0),
                            onSelect = { filter = options[it] },
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                        )
                    }
                }
                item(key = "search") {
                    IosSearchField(
                        query = query,
                        onQueryChange = { query = it },
                        placeholder = stringResource(MR.strings.src_big_search, inKind.size),
                    )
                }
                if (own.isEmpty()) {
                    item(key = "nothing") {
                        Text(
                            stringResource(MR.strings.repo_nothing),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(horizontal = 32.dp, vertical = 12.dp),
                        )
                    }
                }
                if (installed.isNotEmpty()) {
                    item(key = "h-installed") { GroupedSectionHeader(stringResource(MR.strings.repo_installed)) }
                    items(installed.size, key = { "i-" + installed[it].id }) { index ->
                        val source = installed[index]
                        RepoRow(index, installed.size) {
                            AvailableSourceRow(
                                source = source,
                                step = installs[source.id],
                                onGet = source.rowKey()?.takeIf { it in updateKeys }?.let { key ->
                                    { vm.update(listOf(key)) }
                                },
                                updateLabel = source.rowKey() in updateKeys,
                                onUninstall = uninstallableByKey(managed.items, source.rowKey())
                                    ?.let { item -> { uninstalling = item } },
                            )
                        }
                    }
                }
                if (notInstalled.isNotEmpty()) {
                    item(key = "h-not") { GroupedSectionHeader(stringResource(MR.strings.repo_not_installed)) }
                    items(notInstalled.size, key = { "n-" + notInstalled[it].id }) { index ->
                        val source = notInstalled[index]
                        RepoRow(index, notInstalled.size) {
                            AvailableSourceRow(source, installs[source.id], onGet = { vm.install(listOf(source)) })
                        }
                    }
                }
                item(key = "footer") {
                    GroupedSectionFooter(
                        stringResource(MR.strings.repo_languages_footer) +
                            if (grouped.leftOut >
                                0
                            ) {
                                " " + stringResource(MR.strings.src_left_out, grouped.leftOut)
                            } else {
                                ""
                            },
                    )
                }
                if (repoItem != null) {
                    item(key = "remove") {
                        TextButton(
                            onClick = { removing = true },
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        ) { Text(stringResource(MR.strings.repo_remove), color = MaterialTheme.colorScheme.error) }
                    }
                }
            }
        }

        uninstalling?.let { item -> UninstallDialog(item, manage) { uninstalling = null } }
        InstallPermissionHost(vm)

        if (removing && repoItem != null) {
            AlertDialog(
                isDestructive = true,
                onDismissRequest = { removing = false },
                modifier = Modifier.tvFocusOnEnter(),
                title = { Text(stringResource(MR.strings.repo_remove_title, name)) },
                text = { Text(stringResource(MR.strings.repo_remove_message)) },
                confirmButton = {
                    TextButton(onClick = {
                        removing = false
                        manage.remove(manage.plan(listOf(repoItem)), false)
                        navigator.pop()
                    }) { Text(stringResource(MR.strings.repo_remove), color = MaterialTheme.colorScheme.error) }
                },
                dismissButton = {
                    TextButton(onClick = { removing = false }) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
    }
}

@Composable
private fun RepoRow(index: Int, count: Int, content: @Composable () -> Unit) {
    Column(Modifier.groupedRow(index, count)) {
        if (index > 0) HorizontalDivider(Modifier.padding(start = 60.dp), 0.5.dp)
        content()
    }
}

private const val DEBUG_REPO = "debug://big"

private fun debugRepo(): List<AvailableSource> {
    val counts = listOf(
        "en" to 134, "ja" to 88, "es" to 60, "pt" to 40, "de" to 30, "fr" to 30, "id" to 20, "ru" to 20,
        "ar" to 14, "tr" to 14,
    )
    return counts.flatMap { (lang, n) ->
        (1..n).map { i ->
            AvailableSource(
                id = "debug:$lang-$i",
                name = "Example ${lang.uppercase()} %03d".format(i),
                lang = lang,
                runnable = i % 40 != 0,
                installed = lang == "en" && i <= 9,
                kind = SourceKind.NOVELS,
                repoUrl = DEBUG_REPO,
                version = "1.0.${i % 9}",
                icon = null,
                popular = i <= 3,
                updated = (1000 - i).toLong(),
            )
        }
    }
}
