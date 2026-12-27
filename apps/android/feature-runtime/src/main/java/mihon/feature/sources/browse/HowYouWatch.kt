package mihon.feature.sources.browse

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.more.settings.screen.SettingsTorBoxScreen
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.stremio.ui.StremioAddonScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSectionHeader

/**
 * Anime and Movies & TV: how a title is found and streamed, and the order add-ons are asked in (Move up and Move
 * down, so a D-pad reaches it). Lives in Settings › Watching since Sources only lists what is installed.
 */
@Composable
fun HowYouWatch() {
    val navigator = LocalNavigator.currentOrThrow
    val graph = LocalContext.current.appGraph
    val manager = graph.stremioAddonManager
    val scope = rememberCoroutineScope()
    val addons by manager.addons.collectAsStateWithLifecycle()
    val media by graph.mediaSourceManager.installed.collectAsStateWithLifecycle()
    val repos by graph.nuvioPlugins.repos.collectAsStateWithLifecycle()
    val torBox by graph.torBox.connected.collectAsStateWithLifecycle()
    val order = addons.orEmpty().sortedBy { it.position }
    val catalogs = order.filter { it.enabled }.sumOf { it.manifest.catalogs.size }
    val streams = order.count { a -> a.enabled && a.manifest.resources.any { it.name == "stream" } } +
        media?.size.let { it ?: 0 } + repos.orEmpty().size

    Column {
        GroupedRow(
            title = "1 · " + stringResource(MR.strings.src_step_find),
            subtitle = stringResource(MR.strings.src_step_find_detail, catalogs),
            chevron = false,
        )
        GroupedRow(
            title = "2 · " + stringResource(MR.strings.src_step_stream),
            subtitle = stringResource(MR.strings.src_step_stream_detail, streams),
            chevron = false,
        )
        GroupedRow(
            title = "3 · " + stringResource(MR.strings.src_step_faster),
            subtitle = stringResource(if (torBox) MR.strings.src_step_faster_on else MR.strings.src_step_faster_off),
            onClick = { navigator.push(SettingsTorBoxScreen) },
        )
        if (order.isNotEmpty()) {
            GroupedSectionHeader(stringResource(MR.strings.src_stream_order))
            order.forEachIndexed { index, addon ->
                AddonOrderRow(
                    addon = addon,
                    canUp = index > 0,
                    canDown = index < order.lastIndex,
                    onToggle = { scope.launch { manager.setEnabled(addon, it) } },
                    onMove = { delta ->
                        val keys = order.map { it.key }.toMutableList()
                        keys.add(index + delta, keys.removeAt(index))
                        scope.launch { manager.reorder(keys) }
                    },
                    onOpen = { navigator.push(StremioAddonScreen(addon.key)) },
                )
            }
        }
    }
}

@Composable
private fun AddonOrderRow(
    addon: InstalledAddon,
    canUp: Boolean,
    canDown: Boolean,
    onToggle: (Boolean) -> Unit,
    onMove: (Int) -> Unit,
    onOpen: () -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        GroupedRow(
            title = addon.name,
            subtitle = "v${addon.manifest.version}",
            modifier = Modifier.weight(1f),
            onClick = onOpen,
        )
        IconButton(onClick = { onMove(-1) }, enabled = canUp) {
            Icon(MaterialSymbols.Rounded.ArrowUpward, stringResource(MR.strings.src_move_up))
        }
        IconButton(onClick = { onMove(1) }, enabled = canDown) {
            Icon(MaterialSymbols.Rounded.ArrowDownward, stringResource(MR.strings.src_move_down))
        }
        IosSwitch(addon.enabled, onToggle, Modifier.padding(end = 8.dp))
    }
}
