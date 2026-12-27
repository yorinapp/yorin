package mihon.feature.yorinserver.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.jellyfin.ui.SheetField
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.SourcesSection
import mihon.feature.sources.RemoveServerRow
import mihon.feature.suwayomi.ui.SuwayomiServerScreen
import mihon.feature.yorinserver.YorinServerConnections
import mihon.feature.yorinserver.YorinServerRules
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Dns
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.IosColors

/**
 * A connected Yorin server: whether it is connected, its engines' sources and extensions, its repositories (paste a
 * Mihon or CloudStream repository link to add one) and Remove server.
 */
class YorinServerScreen(private val serverId: Long) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val graph = context.appGraph
        val connections = graph.yorinServers
        val demo = remember { YorinServerDemo.server(context, serverId) }
        val records by connections.servers.collectAsState()
        val statuses by connections.statuses.collectAsState()
        val record = demo?.record ?: records.firstOrNull { it.serverId == serverId }
        var loaded by remember { mutableStateOf<Loaded?>(null) }
        var adding by remember { mutableStateOf(false) }

        suspend fun load() {
            val urls = connections.urls(serverId) ?: return
            val current = connections.record(serverId) ?: return
            loaded = try {
                Loaded.read(connections, urls, current)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                loaded
            }
        }
        LaunchedEffect(serverId) {
            if (demo != null) return@LaunchedEffect
            connections.refresh(serverId)
            load()
        }

        Scaffold(topBar = { AppBar(title = "", navigateUp = navigator::pop) }) { padding ->
            if (record == null) {
                EmptyScreen(stringResource(MR.strings.yorin_server_removed), modifier = Modifier.padding(padding))
                return@Scaffold
            }
            val status = demo?.status ?: statuses[serverId] ?: YorinServerConnections.Status()
            val suwayomiId = YorinServerRules.Urls(record.baseUrl, "").suwayomiServerId
            val suwayomiSources = graph.suwayomiServers.record(suwayomiId)?.sources?.size ?: 0
            val view = demo ?: ServerView(
                record = record,
                status = status,
                sourceCount = record.mihonSources.size,
                mihonInstalled = loaded?.mihonInstalled,
                addonCount = record.addons.size,
                csInstalled = loaded?.csInstalled,
                repos = loaded?.repos.orEmpty(),
            )
            val host = record.engines.isEmpty() || YorinServerRules.MIHON in record.engines
            val streams = YorinServerRules.CLOUDSTREAM in record.engines
            val suwayomi = YorinServerRules.SUWAYOMI in record.engines

            LazyColumn(
                contentPadding = PaddingValues(bottom = 32.dp),
                modifier = Modifier.fillMaxSize().padding(padding),
            ) {
                item(key = "head") { Head(view) }
                item(key = "status") { StatusCard(status) }
                if (host) {
                    item(key = "mihon") {
                        GroupedSection(header = stringResource(MR.strings.yorin_server_mihon_header).uppercase()) {
                            GroupedRow(
                                title = stringResource(MR.strings.yorin_server_sources),
                                subtitle = pluralStringResource(
                                    MR.plurals.yorin_server_sources_in_manga,
                                    view.sourceCount,
                                    view.sourceCount,
                                ),
                                onClick = { navigator.push(YorinSourcesScreen(serverId)) },
                            )
                            GroupedDivider()
                            GroupedRow(
                                title = stringResource(MR.strings.yorin_server_extensions),
                                subtitle = view.mihonInstalled?.let {
                                    pluralStringResource(MR.plurals.yorin_server_installed, it, it)
                                },
                                trailing = view.mihonUpdates.takeIf { it > 0 }?.let { n ->
                                    { UpdatesBadge(pluralStringResource(MR.plurals.yorin_server_updates, n, n)) }
                                },
                                onClick = { navigator.push(YorinExtensionsScreen(serverId, YorinServerRules.MIHON)) },
                            )
                        }
                    }
                }
                if (suwayomi) {
                    item(key = "suwayomi") {
                        GroupedSection(header = stringResource(MR.strings.yorin_server_suwayomi_header).uppercase()) {
                            GroupedRow(
                                title = stringResource(MR.strings.yorin_server_sources),
                                subtitle = pluralStringResource(
                                    MR.plurals.yorin_server_sources_in_manga,
                                    suwayomiSources,
                                    suwayomiSources,
                                ),
                                onClick = { navigator.push(SuwayomiServerScreen(suwayomiId)) },
                            )
                        }
                    }
                }
                if (streams || demo != null) {
                    item(key = "cloudstream") {
                        GroupedSection(
                            header = stringResource(MR.strings.yorin_server_cloudstream_header).uppercase(),
                        ) {
                            GroupedRow(
                                title = stringResource(MR.strings.yorin_server_addons),
                                subtitle = pluralStringResource(
                                    MR.plurals.yorin_server_addons_in_movies,
                                    view.addonCount,
                                    view.addonCount,
                                ),
                                onClick = { navigator.push(MediaExtensionsScreen(SourcesSection.ADDONS)) },
                            )
                            GroupedDivider()
                            GroupedRow(
                                title = stringResource(MR.strings.yorin_server_extensions),
                                subtitle = view.csInstalled?.let {
                                    pluralStringResource(MR.plurals.yorin_server_installed, it, it)
                                },
                                onClick = {
                                    navigator.push(YorinExtensionsScreen(serverId, YorinServerRules.CLOUDSTREAM))
                                },
                            )
                        }
                    }
                }
                item(key = "repos") {
                    GroupedSection(header = stringResource(MR.strings.yorin_server_repos_header).uppercase()) {
                        view.repos.forEachIndexed { index, repo ->
                            if (index > 0) GroupedDivider()
                            GroupedRow(
                                title = repo.name,
                                subtitle = repo.extensions?.let {
                                    pluralStringResource(MR.plurals.yorin_server_extensions_count, it, it)
                                },
                                trailing = { KindChip(repo.kind) },
                                onClick = {
                                    navigator.push(
                                        YorinExtensionsScreen(
                                            serverId,
                                            if (repo.kind == YorinServerRules.RepoKind.MIHON) {
                                                YorinServerRules.MIHON
                                            } else {
                                                YorinServerRules.CLOUDSTREAM
                                            },
                                            repo.url,
                                        ),
                                    )
                                },
                            )
                        }
                        if (view.repos.isNotEmpty()) GroupedDivider()
                        GroupedRow(
                            title = stringResource(MR.strings.yorin_server_add_repo),
                            icon = MaterialSymbols.Rounded.Add,
                            chevron = false,
                            titleColor = MaterialTheme.colorScheme.primary,
                            onClick = { adding = true },
                        )
                    }
                    GroupedSectionFooter(stringResource(MR.strings.yorin_server_repos_footer))
                }
                item(key = "remove") {
                    RemoveServerRow(
                        name = record.name,
                        message = stringResource(MR.strings.yorin_server_remove_message),
                        title = stringResource(MR.strings.yorin_server_remove),
                        onRemove = {
                            if (demo == null) scope.launch { connections.disconnect(serverId) }
                            navigator.pop()
                        },
                    )
                    GroupedSectionFooter(stringResource(MR.strings.yorin_server_remove_footer))
                }
            }
        }

        if (adding) {
            AddRepositoryDialog(
                onDismiss = { adding = false },
                onAdd = { link ->
                    if (demo != null) return@AddRepositoryDialog null
                    val result = connections.addRepository(serverId, link)
                    if (result is YorinServerConnections.RepoResult.Added) load()
                    when (result) {
                        is YorinServerConnections.RepoResult.Added -> null
                        is YorinServerConnections.RepoResult.EngineOff ->
                            context.stringResource(MR.strings.yorin_server_repo_engine_off)
                        YorinServerConnections.RepoResult.NotRepository ->
                            context.stringResource(MR.strings.yorin_server_repo_invalid)
                    }
                },
            )
        }
    }
}

/** What a server's page reads from it besides the record. */
private class Loaded(val mihonInstalled: Int?, val csInstalled: Int?, val repos: List<RepoView>) {
    companion object {
        suspend fun read(
            connections: YorinServerConnections,
            urls: YorinServerRules.Urls,
            record: mihon.feature.yorinserver.YorinServerRecord,
        ): Loaded {
            val client = connections.client
            val ready = record.engines
            val mihonInstalled = if (YorinServerRules.MIHON in ready) {
                runCatching { client.mihonInstalled(urls).size }.getOrNull()
            } else {
                null
            }
            val cloud = if (YorinServerRules.CLOUDSTREAM in
                ready
            ) {
                runCatching { client.repos(urls) }.getOrNull()
            } else {
                null
            }
            val repos = record.mihonRepos.map { url ->
                val repo = runCatching { client.mihonRepo(urls, url) }.getOrNull()
                RepoView(
                    url,
                    repo?.store?.name?.ifBlank {
                        null
                    } ?: url.substringAfter("://"),
                    YorinServerRules.RepoKind.MIHON,
                    repo?.extensions?.size,
                )
            } + cloud.orEmpty().map {
                RepoView(
                    it.url,
                    it.name.ifBlank {
                        it.url.substringAfter("://")
                    },
                    YorinServerRules.RepoKind.CLOUDSTREAM,
                    it.extensions.size,
                )
            }
            return Loaded(mihonInstalled, cloud?.sumOf { it.installedCount }, repos)
        }
    }
}

@Composable
private fun Head(view: ServerView) {
    Row(
        Modifier.padding(start = 20.dp, end = 20.dp, top = 4.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(
            Modifier.size(
                56.dp,
            ).clip(RoundedCornerShape(16.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                MaterialSymbols.Rounded.Dns,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(30.dp),
            )
        }
        Column {
            Text(view.record.name, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold)
            Text(
                view.record.subtitle,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

/** The dot, "Connected · server 1.0.0" or what the last check ended in; paused states in orange. */
@Composable
private fun StatusCard(status: YorinServerConnections.Status) {
    val state = status.state
    val connected = state == YorinServerRules.State.CONNECTED
    val text = when {
        state == null -> stringResource(MR.strings.yorin_server_checking)
        connected -> stringResource(MR.strings.yorin_server_status_connected, status.info?.version.orEmpty())
        else -> stringResource(state.message())
    }
    GroupedSection {
        Row(
            Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(
                Modifier.size(9.dp).clip(CircleShape).background(
                    when {
                        connected -> IosColors.Green
                        state == null -> IosColors.Gray
                        else -> IosColors.Orange
                    },
                ),
            )
            Column {
                Text(text, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                if (state != null && !connected) {
                    Text(
                        stringResource(MR.strings.yorin_server_paused_note),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun UpdatesBadge(text: String) {
    Text(
        text,
        color = Color.White,
        fontSize = 12.sp,
        fontWeight = FontWeight.Bold,
        modifier = Modifier.clip(
            CircleShape,
        ).background(MaterialTheme.colorScheme.primary).padding(horizontal = 10.dp, vertical = 3.dp),
    )
}

@Composable
internal fun KindChip(kind: YorinServerRules.RepoKind) {
    val mihon = kind == YorinServerRules.RepoKind.MIHON
    val color = if (mihon) IosColors.Indigo else IosColors.Orange
    Text(
        stringResource(if (mihon) MR.strings.yorin_server_chip_mihon else MR.strings.yorin_server_chip_cloudstream),
        color = color,
        fontSize = 11.sp,
        fontWeight = FontWeight.Bold,
        modifier = Modifier.clip(
            CircleShape,
        ).background(color.copy(alpha = 0.16f)).padding(horizontal = 8.dp, vertical = 2.dp),
    )
}

/** Paste or type a Mihon or CloudStream repository link; [onAdd] answers an error message, or null when it was added. */
@Composable
private fun AddRepositoryDialog(onDismiss: () -> Unit, onAdd: suspend (String) -> String?) {
    val scope = rememberCoroutineScope()
    var link by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        title = { Text(stringResource(MR.strings.yorin_server_add_repo)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    stringResource(MR.strings.yorin_server_add_repo_about),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                SheetField(link, {
                    link = it
                }, stringResource(MR.strings.yorin_server_repo_hint), androidx.compose.ui.text.input.KeyboardType.Uri)
                error?.let { Text(it, color = IosColors.Red, style = MaterialTheme.typography.bodySmall) }
            }
        },
        confirmButton = {
            TextButton(
                enabled = !busy && link.isNotBlank(),
                onClick = {
                    busy = true
                    error = null
                    scope.launch {
                        error = try {
                            onAdd(link)
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            e.message ?: e.javaClass.simpleName
                        }
                        busy = false
                        if (error == null) onDismiss()
                    }
                },
            ) { Text(stringResource(MR.strings.yorin_server_add_repo_button)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) } },
    )
}
