package mihon.feature.media.cloudstream.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.CompanionFailure
import mihon.feature.media.cloudstream.FailureAction
import mihon.feature.media.cloudstream.failureText
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors

/** Why the add-on's install failed, in words, with the button to the page that fixes it when there is one. */
@Composable
fun CompanionFailureNote(modifier: Modifier = Modifier, textStyle: androidx.compose.ui.text.TextStyle? = null) {
    val companion = LocalContext.current.appGraph.cloudStreamCompanion
    val state by companion.state.collectAsStateWithLifecycle()
    val text = failureText(state.failure ?: CompanionFailure.NETWORK)
    Column(modifier) {
        Text(
            stringResource(text.message),
            color = IosColors.Red,
            style =
            textStyle ?: MaterialTheme.typography.bodyMedium,
        )
        text.actionLabel?.let { label ->
            TextButton(
                onClick = {
                    when (text.action) {
                        FailureAction.OPEN_INSTALL_SETTINGS -> companion.openInstallSettings()
                        FailureAction.OPEN_ADDON_REMOVAL -> companion.openAddonRemoval()
                        FailureAction.NONE -> Unit
                    }
                },
            ) { Text(stringResource(label)) }
        }
    }
}
