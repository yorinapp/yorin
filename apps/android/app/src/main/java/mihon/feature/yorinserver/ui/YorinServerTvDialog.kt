package mihon.feature.yorinserver.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import eu.kanade.presentation.util.Screen
import mihon.app.di.appGraph
import mihon.feature.media.jellyfin.ui.SheetButton
import mihon.feature.tv.TvSearchField
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Dns
import mihon.icons.materialsymbols.rounded.Edit
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.LocalIsTv
import tachiyomi.presentation.core.util.tvFocusOnEnter

/**
 * TV: Connect a Yorin server as a dialog. Focus starts on the first server found; "Enter an address" asks for the
 * address and access key with the remote; Back closes (from the entry step, goes back to the list).
 */
@Composable
fun YorinServerTvDialog(onClose: () -> Unit, onOpen: (Screen) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var entering by remember { mutableStateOf(false) }
    var picked by remember { mutableStateOf(false) }
    val model = remember {
        YorinServerConnectModel(context, context.appGraph.yorinServers, scope) { record ->
            onClose()
            onOpen(YorinServerScreen(record.serverId))
        }
    }
    DisposableEffect(model) {
        model.start()
        onDispose(model::stop)
    }
    CompositionLocalProvider(LocalIsTv provides true) {
        Dialog(
            onDismissRequest = { if (entering) entering = false else onClose() },
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Column(
                Modifier
                    .fillMaxWidth(0.62f)
                    .widthIn(max = 1180.dp)
                    .heightIn(max = 880.dp)
                    .clip(RoundedCornerShape(32.dp))
                    .background(MaterialTheme.colorScheme.card)
                    .padding(32.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    stringResource(MR.strings.yorin_server_connect),
                    style = MaterialTheme.typography.headlineMedium,
                    fontWeight = FontWeight.ExtraBold,
                )
                if (!entering) {
                    Text(
                        stringResource(MR.strings.yorin_server_tv_about),
                        style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Column(Modifier.tvFocusOnEnter(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        model.found.forEach { server ->
                            TvServerRow(
                                MaterialSymbols.Rounded.Dns,
                                server.name,
                                foundSubtitle(
                                    server.baseUrl.substringAfter("://").substringBefore(':'),
                                    server.engineLabels,
                                ),
                            ) {
                                model.pick(server)
                                picked = true
                                entering = true
                            }
                        }
                        TvServerRow(
                            MaterialSymbols.Rounded.Edit,
                            stringResource(MR.strings.yorin_server_tv_enter),
                            stringResource(MR.strings.yorin_server_tv_enter_about),
                        ) {
                            picked = false
                            entering = true
                        }
                    }
                    Text(
                        stringResource(MR.strings.yorin_server_tv_hint),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                } else {
                    TvSearchField(
                        query = model.address,
                        onQuery = { model.address = it },
                        onSubmit = { model.address = it },
                        hint = stringResource(MR.strings.yorin_server_address_hint),
                        focusOnOpen = !picked,
                        voice = false,
                    )
                    TvSearchField(
                        query = model.key,
                        onQuery = { model.key = it },
                        onSubmit = {
                            model.key = it
                            model.connect()
                        },
                        hint = stringResource(MR.strings.yorin_server_key_hint),
                        focusOnOpen = picked,
                        voice = false,
                    )
                    model.error?.let {
                        Text(it, color = IosColors.Red, style = MaterialTheme.typography.bodyMedium)
                    }
                    Spacer(Modifier.height(4.dp))
                    SheetButton(
                        text = stringResource(MR.strings.yorin_server_connect_button),
                        enabled = !model.busy && model.address.isNotBlank(),
                        busy = model.busy,
                        onClick = model::connect,
                    )
                }
            }
        }
    }
}

@Composable
private fun TvServerRow(icon: ImageVector, title: String, subtitle: String, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        Box(
            Modifier.size(
                44.dp,
            ).clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                icon,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(24.dp),
            )
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Text(
                subtitle,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
