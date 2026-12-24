package mihon.feature.novels.tracking

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.more.settings.Preference
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverRequests
import eu.kanade.tachiyomi.util.system.openInBrowser
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.tracking.tv.ui.TvTrackerRow
import mihon.feature.media.tracking.tv.ui.loginFailed
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosTextField
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource

private val HardcoverBrand = Color(0xFF1C1C1E)

/** Settings › Tracking › Books: the Hardcover row, logged in with a personal API token from hardcover.app. */
@Composable
fun hardcoverPreferences(): Preference.PreferenceGroup {
    val context = LocalContext.current
    val hardcover = remember { context.appGraph.hardcover }
    var dialog by remember { mutableStateOf(false) }
    if (dialog) HardcoverTokenDialog { dialog = false }
    return Preference.PreferenceGroup(
        title = stringResource(MR.strings.novels_tracking_books),
        preferenceItems = listOf(
            Preference.PreferenceItem.CustomPreference(title = "Hardcover") {
                val loggedIn by hardcover.account.loggedIn.collectAsState()
                val username by hardcover.account.username.collectAsState()
                TvTrackerRow(
                    name = "Hardcover",
                    initials = "HC",
                    color = HardcoverBrand,
                    loggedIn = loggedIn,
                    username = username,
                    onLogIn = { dialog = true },
                    onLogOut = { hardcover.account.logout() },
                )
            },
            Preference.PreferenceItem.InfoPreference(stringResource(MR.strings.hardcover_info)),
        ),
    )
}

/** Takes the pasted token and checks it with Hardcover before keeping it. */
@Composable
private fun HardcoverTokenDialog(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val hardcover = remember { context.appGraph.hardcover }
    val scope = rememberCoroutineScope()
    var token by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(MR.strings.hardcover_token_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(MR.strings.hardcover_info))
                TextButton(onClick = {
                    context.openInBrowser(HardcoverRequests.TOKEN_URL, forceDefaultBrowser = true)
                }) {
                    Text(stringResource(MR.strings.hardcover_get_token))
                }
                IosTextField(
                    value = token,
                    onValueChange = { token = it },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    label = { Text(stringResource(MR.strings.hardcover_token_hint)) },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            Button(
                enabled = token.isNotBlank() && !busy,
                onClick = {
                    busy = true
                    scope.launch {
                        val result = try {
                            Result.success(hardcover.api.login(token))
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            Result.failure(e)
                        }
                        busy = false
                        result.onSuccess {
                            context.toast(MR.strings.login_success)
                            onDismiss()
                        }.onFailure { context.loginFailed(it) }
                    }
                },
            ) {
                if (busy) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                } else {
                    Text(stringResource(MR.strings.login))
                }
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) } },
    )
}
