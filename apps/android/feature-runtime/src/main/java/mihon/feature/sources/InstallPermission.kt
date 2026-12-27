package mihon.feature.sources

import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import eu.kanade.tachiyomi.util.system.launchRequestPackageInstallsPermission
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.theme.LocalDeviceCapabilities

/** [InstallPermissionDialog] while [vm] has held installs back for the permission. */
@Composable
fun InstallPermissionHost(vm: SourcesViewModel) {
    val asking by vm.askingInstallPermission.collectAsStateWithLifecycle()
    if (asking) InstallPermissionDialog(onDismissRequest = vm::dismissInstallPermission)
}

/** Asks for "Install unknown apps", which extension apks need when they go through Android's installer. */
@Composable
fun InstallPermissionDialog(onDismissRequest: () -> Unit) {
    val context = LocalContext.current
    val caps = LocalDeviceCapabilities.current
    AlertDialog(
        onDismissRequest = onDismissRequest,
        modifier = Modifier.tvFocusOnEnter(),
        title = { Text(stringResource(MR.strings.aniyomi_install_permission_title)) },
        text = {
            Text(
                stringResource(
                    if (!caps.supportsTouchGestures) {
                        MR.strings.aniyomi_install_permission_text_tv
                    } else {
                        MR.strings.aniyomi_install_permission_text
                    },
                ),
            )
        },
        confirmButton = {
            TextButton(
                onClick = {
                    onDismissRequest()
                    context.launchRequestPackageInstallsPermission()
                },
                modifier = tvInitialFocus(),
            ) { Text(stringResource(MR.strings.aniyomi_install_permission_open)) }
        },
        dismissButton = {
            TextButton(onClick = onDismissRequest) { Text(stringResource(MR.strings.action_cancel)) }
        },
    )
}
