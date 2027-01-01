package mihon.feature.media.servers

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import mihon.app.di.appGraph
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.jellyfin.ui.MediaServerScreen
import mihon.feature.media.jellyfin.ui.SERVER_KIND_SUWAYOMI
import mihon.feature.media.shares.ui.ShareFolderScreen
import mihon.feature.suwayomi.ui.SuwayomiServerScreen
import mihon.feature.yorinserver.YorinServerRecord
import mihon.feature.yorinserver.ui.YorinServerConnectScreen
import mihon.feature.yorinserver.ui.YorinServerDemo
import mihon.feature.yorinserver.ui.YorinServerScreen
import mihon.feature.yorinserver.ui.YorinServerTvDialog
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Dns
import mihon.icons.materialsymbols.rounded.Lan
import mihon.icons.materialsymbols.roundedfilled.Folder
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import yorin.designsystem.theme.LocalDeviceCapabilities

/** The connected servers for [scope]; nothing when there are none. */
@Composable
fun rememberServerEntries(scope: ServerScope): List<ServerEntry> {
    val graph = LocalContext.current.appGraph
    val media by graph.jellyfinServers.servers.collectAsState()
    val shares by graph.shares.shares.collectAsState()
    val suwayomi by graph.suwayomiServers.servers.collectAsState()
    return remember(scope, media, shares, suwayomi) { ConnectedServers.entries(scope, media, shares, suwayomi) }
}

/**
 * Browse lists' "Your servers": each connected server or folder for [scope], a tap opening its library directly. In
 * Manga the last row connects a Suwayomi server. Nothing for video scopes without servers.
 */
@Composable
fun ConnectedServersSection(scope: ServerScope, modifier: Modifier = Modifier) {
    val entries = rememberServerEntries(scope)
    val context = LocalContext.current
    val yorin by context.appGraph.yorinServers.servers.collectAsState()
    var adding by rememberSaveable { mutableStateOf(false) }
    var addingYorin by remember { mutableStateOf(false) }
    val connectRow = scope == ServerScope.MANGA
    if (entries.isEmpty() && yorin.isEmpty() && !connectRow) return
    val caps = LocalDeviceCapabilities.current
    val useDialog = !caps.supportsTouchGestures || remember { YorinServerDemo.forcesTv(context) }
    val navigator = LocalNavigator.currentOrThrow
    Box(modifier) {
        Rows(
            entries,
            yorin,
            connectRow,
            onConnect = { adding = true },
            onConnectYorin = { if (useDialog) addingYorin = true else navigator.push(YorinServerConnectScreen) },
        )
    }
    if (adding) AddServerSheet(onDismissRequest = { adding = false }, startKind = SERVER_KIND_SUWAYOMI)
    if (addingYorin) YorinServerTvDialog(onClose = { addingYorin = false }, onOpen = navigator::push)
}

@Composable
private fun Rows(
    entries: List<ServerEntry>,
    yorin: List<YorinServerRecord>,
    connectRow: Boolean,
    onConnect: () -> Unit,
    onConnectYorin: () -> Unit,
) {
    val navigator = LocalNavigator.currentOrThrow
    GroupedSection(header = stringResource(MR.strings.library_your_servers)) {
        entries.forEachIndexed { index, entry ->
            if (index > 0) GroupedDivider()
            GroupedRow(
                title = entry.title,
                subtitle = entry.subtitle,
                icon = when (entry) {
                    is ServerEntry.Media -> MaterialSymbols.Rounded.Dns
                    is ServerEntry.Share -> MaterialSymbols.RoundedFilled.Folder
                    is ServerEntry.Suwayomi -> MaterialSymbols.Rounded.Lan
                },
                iconColor = IosColors.Teal,
                onClick = { navigator.push(entry.screen()) },
            )
        }
        yorin.forEachIndexed { index, server ->
            if (entries.isNotEmpty() || index > 0) GroupedDivider()
            GroupedRow(
                title = server.name,
                subtitle = server.subtitle,
                icon = MaterialSymbols.Rounded.Dns,
                iconColor = IosColors.Teal,
                onClick = { navigator.push(YorinServerScreen(server.serverId)) },
            )
        }
        if (connectRow) {
            if (entries.isNotEmpty() || yorin.isNotEmpty()) GroupedDivider()
            GroupedRow(
                title = stringResource(MR.strings.suwayomi_connect),
                subtitle = stringResource(MR.strings.suwayomi_connect_hint).takeIf {
                    entries.isEmpty() &&
                        yorin.isEmpty()
                },
                icon = MaterialSymbols.Rounded.Add,
                chevron = false,
                onClick = onConnect,
            )
            GroupedDivider()
            GroupedRow(
                title = stringResource(MR.strings.yorin_server_connect),
                subtitle = stringResource(MR.strings.yorin_server_connect_hint).takeIf {
                    entries.isEmpty() &&
                        yorin.isEmpty()
                },
                icon = MaterialSymbols.Rounded.Add,
                chevron = false,
                onClick = onConnectYorin,
            )
        }
    }
}

fun ServerEntry.screen(): cafe.adriel.voyager.core.screen.Screen = when (this) {
    is ServerEntry.Media -> MediaServerScreen(sourceId)
    is ServerEntry.Share -> ShareFolderScreen(sourceId, "/")
    is ServerEntry.Suwayomi -> SuwayomiServerScreen(serverId)
}
