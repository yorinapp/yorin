package mihon.feature.media.ui

import android.webkit.WebSettings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import mihon.feature.media.runtime.ChallengeRequired
import mihon.feature.media.runtime.MediaSourceHost
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/**
 * A failed source call. A Cloudflare or captcha check is never solved for the user: it opens the app's WebView,
 * and coming back tells the source the check was passed and retries.
 */
@Composable
fun MediaErrorState(
    error: Throwable,
    host: MediaSourceHost?,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    var pendingHost by rememberSaveable { mutableStateOf<String?>(null) }

    // An event effect, not a resume effect: setting the host must not fire it before the WebView opens.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        pendingHost?.let { passed ->
            pendingHost = null
            host?.challengePassed(passed, runCatching { WebSettings.getDefaultUserAgent(context) }.getOrNull())
            onRetry()
        }
    }

    val challenge = error as? ChallengeRequired
    EmptyScreen(
        message = mediaErrorMessage(context, error),
        icon = MaterialSymbols.Rounded.Error,
        modifier = modifier,
        actions = listOfNotNull(
            challenge?.let {
                EmptyScreenAction(MR.strings.action_open_in_web_view, MaterialSymbols.Rounded.Public) {
                    pendingHost = it.host
                    appNavigator.push(Route.WebView(it.url, it.host))
                }
            },
            EmptyScreenAction(MR.strings.action_retry, MaterialSymbols.Rounded.Refresh, onRetry),
        ),
    )
}
