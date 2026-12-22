package mihon.feature.yorinserver.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Dns
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import yorin.designsystem.theme.LocalDeviceCapabilities

/** Sources › Your servers & folders: the connected Yorin servers and "Connect a Yorin server" (a dialog on TV). */
@Composable
fun YorinServersSection() {
    val navigator = LocalNavigator.currentOrThrow
    val context = LocalContext.current
    val servers by context.appGraph.yorinServers.servers.collectAsState()
    val caps = LocalDeviceCapabilities.current
    val useDialog = !caps.supportsTouchGestures || remember { YorinServerDemo.forcesTv(context) }
    var dialog by remember { mutableStateOf(false) }
    GroupedSection(header = stringResource(MR.strings.yorin_server_group)) {
        servers.forEach { server ->
            GroupedRow(
                title = server.name,
                subtitle = server.subtitle,
                icon = MaterialSymbols.Rounded.Dns,
                onClick = { navigator.push(YorinServerScreen(server.serverId)) },
            )
            GroupedDivider()
        }
        GroupedRow(
            title = stringResource(MR.strings.yorin_server_connect),
            subtitle = stringResource(MR.strings.yorin_server_connect_hint),
            icon = MaterialSymbols.Rounded.Add,
            chevron = false,
            onClick = { if (useDialog) dialog = true else navigator.push(YorinServerConnectScreen) },
        )
    }
    if (dialog) YorinServerTvDialog(onClose = { dialog = false }, onOpen = navigator::push)
}
