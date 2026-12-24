package mihon.feature.media.cloudstream.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import eu.kanade.presentation.components.AdaptiveSheet
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.CompanionInstall
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.LocalIsTv

/**
 * The CloudStream add-on is older than Yorin needs: one blocking sheet (a dialog on TV, focus on the button) with
 * Update. There is no way to go on without it; Back runs [onLeave]. Disappears by itself once the add-on is current.
 */
@Composable
fun CloudStreamUpdateGate(onLeave: () -> Unit) {
    val companion = LocalContext.current.appGraph.cloudStreamCompanion
    val state by companion.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    if (!state.updateRequired) return
    val busy = state.companion == CompanionInstall.DOWNLOADING || state.companion == CompanionInstall.INSTALLING
    val failed = state.companion == CompanionInstall.FAILED
    val update = {
        scope.launch { companion.installCompanion() }
        Unit
    }
    if (LocalIsTv.current) {
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
        AlertDialog(
            onDismissRequest = onLeave,
            icon = { CloudStreamIcon(60.dp) },
            title = { Text(stringResource(MR.strings.cs_update_title)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(MR.strings.cs_update_body))
                    if (failed) CompanionFailureNote()
                }
            },
            confirmButton = {
                Button(onClick = update, enabled = !busy, modifier = Modifier.focusRequester(focus)) {
                    if (busy) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    } else {
                        Text(stringResource(MR.strings.cs_update))
                    }
                }
            },
        )
        return
    }
    AdaptiveSheet(onDismissRequest = onLeave) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            CloudStreamIcon(52.dp)
            Text(stringResource(MR.strings.cs_update_title), style = MaterialTheme.typography.titleLarge)
            Text(stringResource(MR.strings.cs_update_body), color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (failed) CompanionFailureNote()
            Button(onClick = update, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                if (busy) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text(stringResource(MR.strings.cs_installing_addon), Modifier.padding(start = 8.dp))
                } else {
                    Text(stringResource(MR.strings.cs_update))
                }
            }
        }
    }
}
