package mihon.feature.foldersync

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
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
import com.hippo.unifile.UniFile
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Folder
import mihon.icons.materialsymbols.rounded.Mobile
import mihon.icons.materialsymbols.rounded.Sync
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.util.collectAsState

/** The status line under "Folder sync" in Data and storage and at the top of its own screen. */
@Composable
fun folderSyncStatus(sync: FolderSync, state: FolderSync.State): String {
    val on by sync.preferences.enabled.collectAsState()
    val lastSync by sync.preferences.lastSync.collectAsState()
    val folder by sync.preferences.folderName.collectAsState()
    val uri by sync.preferences.treeUri.collectAsState()
    return when {
        uri.isEmpty() -> stringResource(MR.strings.folder_sync_choose)
        !on -> stringResource(MR.strings.folder_sync_off)
        state.syncing -> stringResource(MR.strings.folder_sync_syncing)
        else -> {
            val last = if (lastSync <= 0) {
                stringResource(MR.strings.folder_sync_never)
            } else {
                stringResource(
                    MR.strings.folder_sync_last,
                    DateUtils.getRelativeTimeSpanString(lastSync).toString(),
                )
            }
            if (folder.isEmpty()) last else stringResource(MR.strings.folder_sync_status_with_folder, folder, last)
        }
    }
}

/** Settings › Data and storage › Folder sync (the same `Shiori Sync` folder as Yorin on iPhone, iPad and desktop). */
object FolderSyncScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val sync = remember { context.appGraph.folderSync }
        val scope = rememberCoroutineScope()
        val state by sync.state.collectAsState()
        val enabled by sync.preferences.enabled.collectAsState()
        val folder by sync.preferences.folderName.collectAsState()
        val lastSync by sync.preferences.lastSync.collectAsState()
        var forgetting by remember { mutableStateOf<StoredDevice?>(null) }

        val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
            if (uri != null) {
                val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                // Some devices cannot persist the grant but keep honouring it until the app restarts.
                runCatching { context.contentResolver.takePersistableUriPermission(uri, flags) }
                sync.setFolder(uri, UniFile.fromUri(context, uri)?.name)
            }
        }
        val choose = {
            try {
                pick.launch(null as Uri?)
            } catch (e: ActivityNotFoundException) {
                context.toast(MR.strings.folder_sync_picker_missing)
            }
        }
        val treeUri by sync.preferences.treeUri.collectAsState()
        val configured = treeUri.isNotEmpty()

        Scaffold(
            topBar = { AppBar(title = stringResource(MR.strings.folder_sync_title), navigateUp = navigator::pop) },
        ) { padding ->
            Column(
                Modifier.fillMaxSize().padding(padding).verticalScroll(rememberScrollState()).padding(vertical = 16.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                GroupedSection(
                    header = null,
                    footer = stringResource(MR.strings.folder_sync_summary),
                ) {
                    GroupedRow(
                        title = stringResource(MR.strings.folder_sync_folder),
                        subtitle = if (configured) null else stringResource(MR.strings.folder_sync_choose),
                        icon = MaterialSymbols.Rounded.Folder,
                        value = folder.takeIf { configured && it.isNotEmpty() },
                        onClick = { choose() },
                    )
                    if (configured) {
                        GroupedDivider()
                        GroupedSwitchRow(
                            title = stringResource(MR.strings.folder_sync_enabled),
                            checked = enabled,
                            onCheckedChange = sync::setEnabled,
                            icon = MaterialSymbols.Rounded.Sync,
                        )
                    }
                }
                if (configured && enabled) {
                    GroupedSection(footer = stringResource(MR.strings.folder_sync_footer)) {
                        GroupedRow(
                            title = if (state.syncing) {
                                stringResource(MR.strings.folder_sync_syncing)
                            } else {
                                stringResource(MR.strings.folder_sync_now)
                            },
                            subtitle = folderSyncStatus(sync, state),
                            icon = MaterialSymbols.Rounded.Sync,
                            chevron = false,
                            trailing = if (state.syncing) {
                                { CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp) }
                            } else {
                                null
                            },
                            onClick = if (state.syncing) null else ({ sync.requestSync() }),
                        )
                    }
                    Problems(state, onChoose = { choose() })
                    Devices(state, lastSync, onForget = { forgetting = it })
                }
            }
        }

        forgetting?.let { device ->
            AlertDialog(
                isDestructive = true,
                onDismissRequest = { forgetting = null },
                title = { Text(stringResource(MR.strings.folder_sync_forget_title, device.name)) },
                text = { Text(stringResource(MR.strings.folder_sync_forget_message)) },
                confirmButton = {
                    TextButton(
                        onClick = {
                            forgetting = null
                            scope.launch { sync.forget(device.id) }
                        },
                    ) { Text(stringResource(MR.strings.folder_sync_forget)) }
                },
                dismissButton = {
                    TextButton(onClick = { forgetting = null }) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
    }
}

@Composable
private fun Problems(state: FolderSync.State, onChoose: () -> Unit) {
    val report = state.report
    val failure = state.failure
    val pending = report?.pendingPlaceholders ?: 0
    val skipped = report?.skippedNewer.orEmpty()
    val unreadable = report?.unreadable.orEmpty()
    if (failure == null && pending == 0 && skipped.isEmpty() && unreadable.isEmpty()) return
    GroupedSection(header = stringResource(MR.strings.folder_sync_problems)) {
        var first = true

        /** True for the first row of the section; every later row is preceded by a divider. */
        fun isFirst(): Boolean = first.also { first = false }
        when (failure) {
            FolderSync.Failure.AccessLost -> {
                isFirst()
                GroupedRow(
                    title = stringResource(MR.strings.folder_sync_access_lost),
                    icon = MaterialSymbols.Rounded.Error,
                    iconColor = MaterialTheme.colorScheme.error,
                    chevron = false,
                    onClick = onChoose,
                )
            }
            is FolderSync.Failure.Other -> {
                isFirst()
                GroupedRow(
                    title = failure.message?.takeIf { it.isNotBlank() }
                        ?.let { stringResource(MR.strings.folder_sync_failed, it) }
                        ?: stringResource(MR.strings.folder_sync_failed_unknown),
                    icon = MaterialSymbols.Rounded.Error,
                    iconColor = MaterialTheme.colorScheme.error,
                    chevron = false,
                )
            }
            null -> Unit
        }
        skipped.forEach { entry ->
            if (!isFirst()) GroupedDivider()
            GroupedRow(
                title = stringResource(MR.strings.folder_sync_skipped_newer, fileOf(entry)),
                icon = MaterialSymbols.Rounded.Error,
                iconColor = MaterialTheme.colorScheme.tertiary,
                chevron = false,
            )
        }
        unreadable.forEach { entry ->
            if (!isFirst()) GroupedDivider()
            GroupedRow(
                title = stringResource(MR.strings.folder_sync_unreadable, fileOf(entry)),
                icon = MaterialSymbols.Rounded.Error,
                iconColor = MaterialTheme.colorScheme.tertiary,
                chevron = false,
            )
        }
        if (pending > 0) {
            if (!isFirst()) GroupedDivider()
            GroupedRow(
                title = pluralStringResource(MR.plurals.folder_sync_pending, pending, pending),
                icon = MaterialSymbols.Rounded.Sync,
                chevron = false,
            )
        }
    }
}

/** A report line is "name: reason"; the screen words the reason itself. */
private fun fileOf(entry: String) = entry.substringBefore(": ")

@Composable
private fun Devices(state: FolderSync.State, lastSync: Long, onForget: (StoredDevice) -> Unit) {
    val devices = state.report?.devices.orEmpty()
    GroupedSection(header = stringResource(MR.strings.folder_sync_devices)) {
        if (devices.isEmpty()) {
            GroupedRow(
                title = if (lastSync <= 0) {
                    stringResource(MR.strings.folder_sync_devices_empty_first)
                } else {
                    stringResource(MR.strings.folder_sync_devices_empty)
                },
                chevron = false,
            )
        }
        devices.forEachIndexed { index, device ->
            if (index > 0) GroupedDivider()
            GroupedRow(
                title = device.name,
                subtitle = stringResource(
                    MR.strings.folder_sync_device_info,
                    device.brand,
                    device.libraryCount,
                    DateUtils.getRelativeTimeSpanString(device.writtenAt).toString(),
                ),
                icon = MaterialSymbols.Rounded.Mobile,
                chevron = false,
                trailing = {
                    TextButton(onClick = { onForget(device) }) {
                        Text(stringResource(MR.strings.folder_sync_forget), color = MaterialTheme.colorScheme.error)
                    }
                },
            )
        }
    }
}
