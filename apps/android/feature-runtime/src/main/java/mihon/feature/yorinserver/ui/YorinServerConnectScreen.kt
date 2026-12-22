package mihon.feature.yorinserver.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import mihon.app.di.appGraph
import mihon.feature.media.jellyfin.ui.SheetButton
import mihon.feature.media.jellyfin.ui.SheetField
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.CropFree
import mihon.icons.materialsymbols.rounded.Dns
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.IosColors

/** Sources › Connect a Yorin server (phone): found on the network, scan a QR code, or type the address and key. */
object YorinServerConnectScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val model = remember {
            YorinServerConnectModel(context, context.appGraph.yorinServers, scope) { record ->
                navigator.replace(YorinServerScreen(record.serverId))
            }
        }
        DisposableEffect(model) {
            model.start()
            onDispose(model::stop)
        }
        val scanner = rememberLauncherForActivityResult(ScanContract()) { result ->
            result.contents?.let(model::scanned)
        }

        Scaffold(
            topBar = { AppBar(title = stringResource(MR.strings.yorin_server_connect), navigateUp = navigator::pop) },
        ) { padding ->
            Column(
                Modifier
                    .fillMaxSize()
                    .padding(padding)
                    .verticalScroll(rememberScrollState())
                    .padding(bottom = 32.dp),
            ) {
                Text(
                    stringResource(MR.strings.yorin_server_connect_about),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 32.dp, vertical = 8.dp),
                )
                GroupedSectionHeader(
                    stringResource(MR.strings.yorin_server_found_header),
                    trailing = {
                        if (model.searching) {
                            CircularProgressIndicator(Modifier.size(12.dp), strokeWidth = 2.dp)
                        }
                    },
                )
                if (model.found.isNotEmpty()) {
                    GroupedSection {
                        model.found.forEachIndexed { index, server ->
                            if (index > 0) GroupedDivider()
                            GroupedRow(
                                title = server.name,
                                subtitle = foundSubtitle(
                                    server.baseUrl.substringAfter("://").substringBefore(':'),
                                    server.engineLabels,
                                ),
                                icon = MaterialSymbols.Rounded.Dns,
                                onClick = { model.pick(server) },
                            )
                        }
                    }
                }
                Spacer(Modifier.height(12.dp))
                GroupedSection {
                    GroupedRow(
                        title = stringResource(MR.strings.yorin_server_scan),
                        subtitle = stringResource(MR.strings.yorin_server_scan_about),
                        icon = MaterialSymbols.Rounded.CropFree,
                        iconColor = IosColors.Gray,
                        onClick = {
                            scanner.launch(
                                ScanOptions()
                                    .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                                    .setPrompt("")
                                    .setBeepEnabled(false)
                                    .setOrientationLocked(false),
                            )
                        },
                    )
                }
                GroupedSectionHeader(stringResource(MR.strings.yorin_server_enter_header))
                ConnectFields(model, Modifier.padding(horizontal = 16.dp))
                GroupedSectionFooter(stringResource(MR.strings.yorin_server_connect_footer))
            }
        }
    }
}

/** The address and access key, the error and the Connect button. */
@Composable
internal fun ConnectFields(model: YorinServerConnectModel, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(10.dp)) {
        SheetField(
            value = model.address,
            onChange = { model.address = it },
            placeholder = stringResource(MR.strings.yorin_server_address_hint),
            type = KeyboardType.Uri,
        )
        SheetField(
            value = model.key,
            onChange = { model.key = it },
            placeholder = stringResource(MR.strings.yorin_server_key_hint),
            type = KeyboardType.Password,
            action = androidx.compose.ui.text.input.ImeAction.Go,
            onGo = model::connect,
        )
        model.error?.let {
            Text(
                it,
                color = IosColors.Red,
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(horizontal = 4.dp),
            )
        }
        SheetButton(
            text = stringResource(MR.strings.yorin_server_connect_button),
            enabled = !model.busy && model.address.isNotBlank(),
            busy = model.busy,
            onClick = model::connect,
        )
    }
}
