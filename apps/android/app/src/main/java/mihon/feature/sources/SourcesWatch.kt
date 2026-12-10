package mihon.feature.sources

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.managesources.ItemIcon
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.managesources.settingsScreen
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.ui.extensions.MediaExtensionsScreen
import mihon.feature.media.ui.extensions.SourcesSection
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import cafe.adriel.voyager.core.screen.Screen as VoyagerScreen

/**
 * Anime and Movies & TV start with How you watch (Find, Stream, Faster streams) and the stream order, then the groups:
 * add-ons (on/off, reorder), providers and plugins, your servers, and faster streams. Reordering uses Move up and Move
 * down, so a D-pad reaches it too.
 */
fun LazyListScope.watchSection(
    kind: SourceKind,
    items: List<ManagedItem>,
    vm: SourcesViewModel,
    push: (VoyagerScreen) -> Unit,
) {
    val inKind = items.filter { kind in it.kinds }
    val addons = inKind.filter { it.ref is ManagedRef.StremioAddon }
    val plugins = inKind.filter { it.ref is ManagedRef.PluginRepo }
    val servers = inKind.filter { it.section == ManageSection.SERVERS }

    item(key = "watch-how") {
        val graph = LocalContext.current.appGraph
        val installed by graph.stremioAddonManager.addons.collectAsState()
        val torBox by graph.torBox.connected.collectAsState()
        val catalogs = installed.orEmpty().filter { it.enabled }.sumOf { it.manifest.catalogs.size }
        val streamSources =
            installed.orEmpty().count { a -> a.enabled && a.manifest.resources.any { it.name == "stream" } } +
                inKind.count { it.ref is ManagedRef.MediaSource || it.ref is ManagedRef.AniyomiExtension } +
                plugins.size
        GroupedSectionHeader(stringResource(MR.strings.src_how_you_watch))
        tachiyomi.presentation.core.theme.GroupedSection {
            GroupedRow(
                title = "1 · " + stringResource(MR.strings.src_step_find),
                subtitle = stringResource(MR.strings.src_step_find_detail, catalogs),
                chevron = false,
            )
            GroupedRow(
                title = "2 · " + stringResource(MR.strings.src_step_stream),
                subtitle = stringResource(MR.strings.src_step_stream_detail, streamSources),
                chevron = false,
            )
            GroupedRow(
                title = "3 · " + stringResource(MR.strings.src_step_faster),
                subtitle = stringResource(
                    if (torBox) MR.strings.src_step_faster_on else MR.strings.src_step_faster_off,
                ),
                onClick = { push(MediaExtensionsScreen(SourcesSection.STREAMING)) },
            )
            GroupedRow(
                title = stringResource(MR.strings.src_stream_order),
                trailing = {
                    TextButton(onClick = { push(MediaExtensionsScreen(SourcesSection.ADDONS)) }) {
                        Text(stringResource(MR.strings.src_change))
                    }
                },
                chevron = false,
            )
        }
    }
    if (addons.isNotEmpty()) {
        item(key = "watch-addons") {
            val manager = LocalContext.current.appGraph.stremioAddonManager
            val current by manager.addons.collectAsState()
            val scope = rememberCoroutineScope()
            val order = current.orEmpty().sortedBy { it.position }
            GroupedSectionHeader(stringResource(MR.strings.src_group_addons))
            tachiyomi.presentation.core.theme.GroupedSection {
                order.forEachIndexed { index, addon ->
                    AddonRow(
                        addon = addon,
                        item = addons.firstOrNull { it.ref == ManagedRef.StremioAddon(addon.key) },
                        canUp = index > 0,
                        canDown = index < order.lastIndex,
                        onToggle = { scope.launch { manager.setEnabled(addon, it) } },
                        onMove = { delta ->
                            val keys = order.map { it.key }.toMutableList()
                            keys.add(index + delta, keys.removeAt(index))
                            scope.launch { manager.reorder(keys) }
                        },
                        open = push,
                    )
                }
            }
        }
    }
    if (plugins.isNotEmpty()) {
        item(key = "watch-plugins") {
            GroupedSectionHeader(stringResource(MR.strings.src_group_providers))
            tachiyomi.presentation.core.theme.GroupedSection {
                plugins.forEach { plugin ->
                    GroupedRow(
                        title = plugin.title,
                        subtitle = plugin.subtitle,
                        onClick = { settingsScreen(plugin.ref)?.let(push) },
                    )
                }
            }
        }
    }
    if (servers.isNotEmpty()) {
        item(key = "watch-servers") {
            GroupedSectionHeader(stringResource(MR.strings.src_group_servers))
            tachiyomi.presentation.core.theme.GroupedSection {
                servers.forEach { server ->
                    GroupedRow(
                        title = server.title,
                        subtitle = server.subtitle,
                        onClick = { settingsScreen(server.ref)?.let(push) },
                    )
                }
            }
        }
    }
    item(key = "watch-faster") {
        GroupedSectionHeader(stringResource(MR.strings.src_group_faster))
        tachiyomi.presentation.core.theme.GroupedSection {
            GroupedRow(
                title = stringResource(MR.strings.src_torbox_row),
                onClick = { push(MediaExtensionsScreen(SourcesSection.STREAMING)) },
            )
        }
    }
}

@Composable
private fun AddonRow(
    addon: InstalledAddon,
    item: ManagedItem?,
    canUp: Boolean,
    canDown: Boolean,
    onToggle: (Boolean) -> Unit,
    onMove: (Int) -> Unit,
    open: (VoyagerScreen) -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        GroupedRow(
            title = addon.name,
            subtitle = "v${addon.manifest.version}",
            chevron = item != null,
            modifier = Modifier.weight(1f),
            onClick = item?.let { { settingsScreen(it.ref)?.let(open) } },
        )
        IconButton(onClick = { onMove(-1) }, enabled = canUp) {
            androidx.compose.material3.Icon(MaterialSymbols.Rounded.ArrowUpward, stringResource(MR.strings.src_move_up))
        }
        IconButton(onClick = { onMove(1) }, enabled = canDown) {
            androidx.compose.material3.Icon(
                MaterialSymbols.Rounded.ArrowDownward,
                stringResource(MR.strings.src_move_down),
            )
        }
        IosSwitch(addon.enabled, onToggle, Modifier.padding(end = 8.dp))
    }
}
