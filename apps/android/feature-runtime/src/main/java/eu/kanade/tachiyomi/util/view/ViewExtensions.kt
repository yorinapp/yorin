@file:Suppress("NOTHING_TO_INLINE")

package eu.kanade.tachiyomi.util.view

import android.content.res.Resources
import android.graphics.Rect
import android.view.View
import android.widget.EditText
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionContext
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.platform.ViewCompositionStrategy
import androidx.compose.ui.unit.dp
import androidx.core.view.inputmethod.EditorInfoCompat
import dev.zacsweers.metrox.viewmodel.LocalMetroViewModelFactory
import eu.kanade.domain.base.BasePreferences
import eu.kanade.presentation.more.settings.LocalPreferenceMinHeight
import eu.kanade.presentation.theme.TachiyomiTheme
import eu.kanade.tachiyomi.util.system.canOpenLink
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import mihon.app.di.appGraph
import tachiyomi.presentation.core.util.tvBackKey
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.components.YorinQrLinkFallback

inline fun ComponentActivity.setComposeContent(
    parent: CompositionContext? = null,
    crossinline content: @Composable () -> Unit,
) {
    val caps = appGraph.deviceCapabilities
    setContent(parent) {
        TachiyomiTheme {
            CompositionLocalProvider(
                LocalTextStyle provides MaterialTheme.typography.bodySmall,
                LocalContentColor provides MaterialTheme.colorScheme.onBackground,
                LocalMetroViewModelFactory provides appGraph.viewModelFactory,
            ) {
                DeviceChrome(caps) { content() }
            }
        }
    }
}

@PublishedApi
@Composable
internal fun DeviceChrome(caps: DeviceCapabilities, content: @Composable () -> Unit) {
    if (caps.isDpad) {
        CompositionLocalProvider(LocalPreferenceMinHeight provides 64.dp) {
            Box(Modifier.tvBackKey(), propagateMinConstraints = true) {
                LinkQrFallback(caps.hasBrowser, content)
            }
        }
    } else {
        LinkQrFallback(caps.hasBrowser, content)
    }
}

@Composable
private fun LinkQrFallback(hasBrowser: Boolean, content: @Composable () -> Unit) {
    if (hasBrowser) {
        content()
        return
    }
    var unopened by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val system = LocalUriHandler.current
    val uriHandler = remember(context, system) {
        object : UriHandler {
            override fun openUri(uri: String) {
                if (!context.canOpenLink(uri)) {
                    unopened = uri
                    return
                }
                try {
                    system.openUri(uri)
                } catch (_: IllegalArgumentException) {
                    unopened = uri
                }
            }
        }
    }
    CompositionLocalProvider(LocalUriHandler provides uriHandler) {
        content()
        unopened?.let { YorinQrLinkFallback(it, onDismissRequest = { unopened = null }) }
    }
}

fun ComposeView.setComposeContent(
    content: @Composable () -> Unit,
) {
    val caps = context.appGraph.deviceCapabilities
    setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
    setContent {
        TachiyomiTheme {
            CompositionLocalProvider(
                LocalTextStyle provides MaterialTheme.typography.bodySmall,
                LocalContentColor provides MaterialTheme.colorScheme.onBackground,
            ) {
                DeviceChrome(caps, content)
            }
        }
    }
}

fun View?.isVisibleOnScreen(): Boolean {
    if (this == null) {
        return false
    }
    if (!this.isShown) {
        return false
    }
    val actualPosition = Rect()
    this.getGlobalVisibleRect(actualPosition)
    val screen =
        Rect(0, 0, Resources.getSystem().displayMetrics.widthPixels, Resources.getSystem().displayMetrics.heightPixels)
    return actualPosition.intersect(screen)
}

/**
 * Sets [EditorInfoCompat.IME_FLAG_NO_PERSONALIZED_LEARNING] in imeOptions while [BasePreferences.incognitoMode] is
 * true. Some IMEs may not respect this flag.
 */
fun EditText.setIncognito(basePreferences: BasePreferences, viewScope: CoroutineScope) {
    basePreferences.incognitoMode.changes()
        .onEach {
            imeOptions = if (it) {
                imeOptions or EditorInfoCompat.IME_FLAG_NO_PERSONALIZED_LEARNING
            } else {
                imeOptions and EditorInfoCompat.IME_FLAG_NO_PERSONALIZED_LEARNING.inv()
            }
        }
        .launchIn(viewScope)
}
