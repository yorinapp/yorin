package mihon.feature.yorinserver.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceScreen
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.CloudStreamAddon
import mihon.feature.yorinserver.MihonAvailable
import mihon.feature.yorinserver.MihonInstalled
import mihon.feature.yorinserver.YorinServerRules
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.IosColors

/** One extension row of a server: installed (Uninstall, Update) or available (Install). */
private class ExtensionItem(
    val id: String,
    val name: String,
    val subtitle: String,
    val installed: Boolean,
    val hasUpdate: Boolean,
    val install: suspend () -> Unit,
    val uninstall: suspend () -> Unit,
)

/**
 * A server's extensions for one engine, installed on the server: what is installed, then what its repositories offer.
 * [repoUrl] shows that repository only.
 */
class YorinExtensionsScreen(
    private val serverId: Long,
    private val engine: String,
    private val repoUrl: String? = null,
) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val connections = LocalContext.current.appGraph.yorinServers
        val scope = rememberCoroutineScope()
        var items by remember { mutableStateOf<List<ExtensionItem>?>(null) }
        var error by remember { mutableStateOf<String?>(null) }
        var working by remember { mutableStateOf<String?>(null) }
        var reload by remember { mutableStateOf(0) }
        var otherTitles by remember { mutableStateOf<List<CloudStreamAddon>>(emptyList()) }

        val context = LocalContext.current
        val demo = remember {
            YorinServerDemo.cloudStreamAddons(context, serverId).takeIf { engine == YorinServerRules.CLOUDSTREAM }
        }

        LaunchedEffect(serverId, reload) {
            if (demo != null) {
                otherTitles = otherTitles.ifEmpty { demo }
                items = demo.map { ExtensionItem(it.internalName, it.name, "EN · 1.0", true, false, {}, {}) }
                return@LaunchedEffect
            }
            val urls = connections.urls(serverId) ?: return@LaunchedEffect
            if (engine == YorinServerRules.CLOUDSTREAM) {
                // An engine without the setting sends no field: the section stays hidden.
                otherTitles = try {
                    connections.client.addonList(urls).filter { it.useForOtherTitles != null }
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    emptyList()
                }
            }
            try {
                error = null
                items = if (engine == YorinServerRules.CLOUDSTREAM) {
                    cloudStreamItems(connections, serverId, urls, repoUrl)
                } else {
                    mihonItems(connections, serverId, urls, repoUrl)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: e.javaClass.simpleName
                items = items ?: emptyList()
            }
        }

        fun run(item: ExtensionItem, block: suspend () -> Unit) {
            if (working != null) return
            working = item.id
            scope.launch {
                try {
                    error = null
                    block()
                    reload++
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    error = e.message ?: e.javaClass.simpleName
                }
                working = null
            }
        }

        /** Turns [names] on or off at once: the switches follow at once, and the engine's answer settles them. */
        fun setOtherTitles(names: Set<String>, value: Boolean) {
            otherTitles = otherTitles.map { if (it.internalName in names) it.copy(useForOtherTitles = value) else it }
            if (demo != null) return
            scope.launch {
                try {
                    val urls = connections.urls(serverId) ?: return@launch
                    names.forEach { connections.client.setUseForOtherTitles(urls, it, value) }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    error = e.message ?: e.javaClass.simpleName
                    reload++
                }
            }
        }

        Scaffold(
            topBar = {
                AppBar(title = stringResource(MR.strings.yorin_server_extensions), navigateUp = navigator::pop)
            },
        ) { padding ->
            val list = items
            when {
                list == null -> Column(Modifier.padding(padding).padding(24.dp)) {
                    CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
                }
                list.isEmpty() && error == null ->
                    EmptyScreen(
                        stringResource(MR.strings.yorin_server_no_extensions),
                        modifier = Modifier.padding(padding),
                    )
                else -> LazyColumn(
                    contentPadding = PaddingValues(bottom = 32.dp),
                    modifier = Modifier.fillMaxSize().padding(padding),
                ) {
                    error?.let { message ->
                        item(key = "error") {
                            Text(
                                message,
                                color = IosColors.Red,
                                style = MaterialTheme.typography.bodySmall,
                                modifier = Modifier.padding(horizontal = 32.dp, vertical = 8.dp),
                            )
                        }
                    }
                    if (otherTitles.isNotEmpty()) {
                        item(key = "other-titles") {
                            OtherTitlesSection(otherTitles, ::setOtherTitles)
                        }
                    }
                    items(list, key = { it.id }) { item ->
                        GroupedSection(Modifier.padding(top = 8.dp)) {
                            GroupedRow(
                                title = item.name,
                                subtitle = item.subtitle,
                                chevron = false,
                                trailing = {
                                    if (working == item.id) {
                                        CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                                    } else {
                                        Column(verticalArrangement = Arrangement.Center) {
                                            when {
                                                !item.installed -> TextButton(onClick = { run(item, item.install) }) {
                                                    Text(stringResource(MR.strings.ext_install))
                                                }
                                                item.hasUpdate -> TextButton(onClick = { run(item, item.install) }) {
                                                    Text(stringResource(MR.strings.ext_update))
                                                }
                                                else -> TextButton(onClick = { run(item, item.uninstall) }) {
                                                    Text(
                                                        stringResource(MR.strings.ext_uninstall),
                                                        color = IosColors.Red,
                                                    )
                                                }
                                            }
                                        }
                                    }
                                },
                            )
                        }
                    }
                }
            }
        }
    }

    @Composable
    private fun OtherTitlesSection(addons: List<CloudStreamAddon>, onChange: (Set<String>, Boolean) -> Unit) {
        val names = addons.map { it.internalName }.toSet()
        GroupedSection(
            modifier = Modifier.padding(top = 8.dp),
            footer = stringResource(MR.strings.yorin_server_other_titles_footer),
        ) {
            GroupedSwitchRow(
                title = stringResource(MR.strings.yorin_server_other_titles),
                checked = addons.all { it.useForOtherTitles == true },
                onCheckedChange = { onChange(names, it) },
            )
        }
        GroupedSection(Modifier.padding(top = 8.dp)) {
            addons.forEachIndexed { index, addon ->
                if (index > 0) GroupedDivider()
                GroupedSwitchRow(
                    title = addon.name,
                    checked = addon.useForOtherTitles == true,
                    onCheckedChange = { onChange(setOf(addon.internalName), it) },
                )
            }
        }
    }

    private suspend fun cloudStreamItems(
        connections: mihon.feature.yorinserver.YorinServerConnections,
        serverId: Long,
        urls: YorinServerRules.Urls,
        repoUrl: String?,
    ): List<ExtensionItem> {
        val client = connections.client
        return client.repos(urls).filter { repoUrl == null || it.url == repoUrl }.flatMap { repo ->
            repo.extensions.map { ext ->
                ExtensionItem(
                    id = repo.url + "#" + ext.internalName,
                    name = ext.name,
                    subtitle = listOfNotNull(
                        ext.language?.uppercase(),
                        ext.version.toString().takeIf {
                            ext.version > 0
                        },
                        repo.name.ifBlank { null },
                    )
                        .joinToString(" · "),
                    installed = ext.installed,
                    hasUpdate = ext.hasUpdate,
                    install = {
                        client.install(urls, repo.url, ext.internalName)
                        connections.refreshAddons(serverId)
                    },
                    uninstall = {
                        client.uninstall(urls, ext.internalName)
                        connections.refreshAddons(serverId)
                    },
                )
            }
        }.sortedWith(compareByDescending<ExtensionItem> { it.installed }.thenBy { it.name.lowercase() })
    }

    private suspend fun mihonItems(
        connections: mihon.feature.yorinserver.YorinServerConnections,
        serverId: Long,
        urls: YorinServerRules.Urls,
        repoUrl: String?,
    ): List<ExtensionItem> {
        val client = connections.client
        val installed = client.mihonInstalled(urls).associateBy { it.pkgName }
        val repos = connections.record(serverId)?.mihonRepos.orEmpty().filter { repoUrl == null || it == repoUrl }
        val available = repos.flatMap { url ->
            val repo = runCatching { client.mihonRepo(urls, url) }.getOrNull() ?: return@flatMap emptyList()
            repo.extensions.map { it to repo.store.signingKey }
        }.distinctBy { it.first.pkg }
        val refresh: suspend () -> Unit = { connections.refreshMihonSources(serverId) }
        val items = installed.values.filter {
            repoUrl == null || it.pkgName in available.map { a -> a.first.pkg }
        }.map { ext ->
            val offer = available.firstOrNull { it.first.pkg == ext.pkgName }
            ExtensionItem(
                id = ext.pkgName,
                name = ext.name,
                subtitle = extensionSubtitle(ext),
                installed = true,
                hasUpdate = offer != null && offer.first.versionName != ext.versionName,
                install = {
                    offer?.let { (a, key) -> client.mihonInstall(urls, a, key) }
                    refresh()
                },
                uninstall = {
                    client.mihonUninstall(urls, ext.pkgName)
                    refresh()
                },
            )
        }
        val offered = available.filter { it.first.pkg !in installed }.map { (a, key) ->
            ExtensionItem(
                id = a.pkg,
                name = a.name,
                subtitle = listOf(a.lang.uppercase(), a.versionName).filter { it.isNotEmpty() }.joinToString(" · "),
                installed = false,
                hasUpdate = false,
                install = {
                    client.mihonInstall(urls, a, key)
                    refresh()
                },
                uninstall = {},
            )
        }
        return items.sortedBy { it.name.lowercase() } + offered.sortedBy { it.name.lowercase() }
    }

    private fun extensionSubtitle(ext: MihonInstalled) =
        listOf(ext.lang.uppercase(), ext.versionName).filter { it.isNotEmpty() }.joinToString(" · ")
}

/** The sources of a server's Mihon host; each opens the normal source page. */
class YorinSourcesScreen(private val serverId: Long) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val connections = LocalContext.current.appGraph.yorinServers
        val sources = connections.record(serverId)?.mihonSources.orEmpty()
        Scaffold(
            topBar = { AppBar(title = stringResource(MR.strings.yorin_server_sources), navigateUp = navigator::pop) },
        ) { padding ->
            if (sources.isEmpty()) {
                EmptyScreen(stringResource(MR.strings.yorin_server_no_sources), modifier = Modifier.padding(padding))
                return@Scaffold
            }
            LazyColumn(
                contentPadding = PaddingValues(bottom = 32.dp),
                modifier = Modifier.fillMaxSize().padding(padding),
            ) {
                item(key = "sources") {
                    GroupedSection {
                        sources.forEachIndexed { index, source ->
                            if (index > 0) GroupedDivider()
                            val id = source.id.toLongOrNull() ?: return@forEachIndexed
                            GroupedRow(
                                title = source.name,
                                subtitle = source.lang.uppercase(),
                                onClick = { navigator.push(BrowseSourceScreen(id, null)) },
                            )
                        }
                    }
                }
            }
        }
    }
}
