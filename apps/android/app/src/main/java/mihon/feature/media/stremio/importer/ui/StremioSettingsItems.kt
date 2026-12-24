package mihon.feature.media.stremio.importer.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.more.settings.Preference
import mihon.app.di.appGraph
import mihon.feature.media.stremio.importer.StremioImporter
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.LocalIsTv
import java.text.DateFormat
import java.util.Date

/**
 * The rows under Settings › Tracking: "Import from Stremio", which once signed in becomes the account (its email),
 * "Import again" and "Disconnect".
 */
@Composable
fun stremioImportPreferences(): List<Preference.PreferenceItem.TextPreference> {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val importer = remember { context.appGraph.stremioImporter }
    val connected by importer.account.connected.collectAsStateWithLifecycle()
    val email by importer.account.email.collectAsStateWithLifecycle()
    val lastImport by importer.account.lastImportAt.collectAsStateWithLifecycle()
    val phase by importer.phase.collectAsStateWithLifecycle()
    var confirming by remember { mutableStateOf(false) }
    var tvOpen by remember { mutableStateOf(false) }
    val tv = LocalIsTv.current || remember { StremioImportDemo.forcesTv(context) }
    val open = {
        if (!StremioImportDemo.active(context)) importer.begin()
        if (tv) tvOpen = true else navigator.push(StremioImportScreen())
    }
    LaunchedEffect(Unit) { StremioImportDemo.apply(context, importer) }

    if (tvOpen) {
        CompositionLocalProvider(LocalIsTv provides true) {
            StremioTvDialog(importer, onClose = { tvOpen = false })
        }
    }

    if (confirming) {
        AlertDialog(
            isDestructive = true,
            onDismissRequest = { confirming = false },
            title = { Text(stringResource(MR.strings.stremio_disconnect_title)) },
            text = { Text(stringResource(MR.strings.stremio_disconnect_message)) },
            dismissButton = {
                TextButton(onClick = { confirming = false }) { Text(stringResource(MR.strings.action_cancel)) }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirming = false
                        importer.disconnect()
                    },
                ) {
                    Text(stringResource(MR.strings.stremio_disconnect), color = MaterialTheme.colorScheme.error)
                }
            },
        )
    }

    if (!connected) {
        return listOf(
            Preference.PreferenceItem.TextPreference(
                title = stringResource(MR.strings.stremio_import_title),
                subtitle = stringResource(MR.strings.stremio_import_summary),
                onClick = open,
            ),
        )
    }
    val last = lastImport?.let { DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(it)) }
    val account = email?.takeIf { it.isNotEmpty() }
    val accountLine = when {
        account != null && last != null -> stringResource(MR.strings.stremio_account_last_import, account, last)
        account != null -> account
        else -> stringResource(MR.strings.stremio_account_signed_in)
    }
    val running = phase as? StremioImporter.Phase.Importing
    return listOf(
        Preference.PreferenceItem.TextPreference(
            title = stringResource(MR.strings.stremio_account_title),
            subtitle = accountLine,
        ),
        if (running != null) {
            Preference.PreferenceItem.TextPreference(
                title = stringResource(MR.strings.stremio_importing_row, running.current),
                onClick = { if (tv) tvOpen = true else navigator.push(StremioImportScreen()) },
            )
        } else {
            Preference.PreferenceItem.TextPreference(
                title = stringResource(MR.strings.stremio_import_again),
                onClick = open,
            )
        },
        Preference.PreferenceItem.TextPreference(
            title = stringResource(MR.strings.stremio_disconnect),
            onClick = { confirming = true },
        ),
    )
}
