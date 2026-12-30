package mihon.feature.jssources

import android.webkit.CookieManager
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.webview.WebViewActivity
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import mihon.app.di.appGraph
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.IosCheckmark
import tachiyomi.presentation.core.components.IosTextField
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection

/**
 * An installed Paperback, Mana, Suwatte or Seanime source: the rows of its `getSettingsForm`, and the Cloudflare step
 * when the source asks for one. Every change goes to the source (`setSetting`), which answers with the refreshed form.
 */
class ShimSourceScreen(private val pkg: String) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val scope = rememberCoroutineScope()
        val context = LocalContext.current
        val installed by context.appGraph.jsExtensionManager.installed.collectAsState()
        val extension = installed?.get(pkg)
        val source = extension?.sources?.firstOrNull()
        var form by remember { mutableStateOf<ShimForm?>(null) }
        var editing by remember { mutableStateOf<ShimRow?>(null) }
        var error by remember { mutableStateOf<String?>(null) }
        var saved by remember { mutableStateOf(false) }
        var pendingUrl by remember { mutableStateOf<String?>(null) }

        LaunchedEffect(source) {
            form = source?.takeIf { it.hasSettingsForm }?.let { runCatching { it.settingsForm() }.getOrNull() }
        }
        val set: (ShimRow, JsonElement) -> Unit = { row, value ->
            scope.launch {
                error = null
                try {
                    form = source?.setSetting(row.key, value) ?: form
                } catch (e: Exception) {
                    error = e.message
                }
            }
        }

        Scaffold(topBar = { AppBar(title = extension?.info?.name.orEmpty(), navigateUp = navigator::pop) }) { padding ->
            if (source == null) return@Scaffold
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(bottom = 24.dp)) {
                val sections = form?.sections.orEmpty()
                if (source.hasSettingsForm && sections.isEmpty()) {
                    item { Text(stringResource(MR.strings.shim_settings_empty), Modifier.padding(16.dp)) }
                }
                sections.forEach { section ->
                    item {
                        GroupedSection(header = section.title, footer = section.footer) {
                            section.rows.forEachIndexed { index, row ->
                                if (index > 0) GroupedDivider()
                                ShimRowView(row, onToggle = { set(row, JsonPrimitive(it)) }) { editing = row }
                            }
                        }
                    }
                }
                error?.let { message -> item { Text(message, Modifier.padding(16.dp)) } }
                if (source.hasCloudflare) {
                    item {
                        GroupedSection(footer = stringResource(MR.strings.shim_cloudflare_footer)) {
                            GroupedRow(
                                title = stringResource(MR.strings.shim_cloudflare_row),
                                value = if (saved) stringResource(MR.strings.shim_cloudflare_saved) else null,
                                onClick = {
                                    scope.launch {
                                        val request = runCatching { source.cloudflareRequest() }.getOrNull()
                                            ?: return@launch
                                        pendingUrl = request.url
                                        context.startActivity(
                                            WebViewActivity.newIntent(context, request.url, source.id, source.name),
                                        )
                                    }
                                },
                            )
                        }
                    }
                }
            }
        }
        // Back from the WebView: the cookies it ended with go to the source
        val lifecycle = LocalLifecycleOwner.current.lifecycle
        DisposableEffect(lifecycle, source) {
            val observer = LifecycleEventObserver { _, event ->
                val url = pendingUrl
                if (event == Lifecycle.Event.ON_RESUME && url != null && source != null) {
                    pendingUrl = null
                    scope.launch {
                        runCatching { source.saveCloudflareCookies(webViewCookies(url)) }.onSuccess { saved = true }
                    }
                }
            }
            lifecycle.addObserver(observer)
            onDispose { lifecycle.removeObserver(observer) }
        }

        editing?.let { row ->
            ShimRowDialog(row, onDismissRequest = { editing = null }) {
                set(row, it)
                editing = null
            }
        }
    }
}

/** The cookies the app's WebView holds for [url], as the source's check cookies. */
internal fun webViewCookies(url: String): List<ShimCookie> {
    val host = android.net.Uri.parse(url).host.orEmpty()
    return CookieManager.getInstance().getCookie(url).orEmpty().split(';').mapNotNull { part ->
        val name = part.substringBefore('=').trim()
        if (name.isEmpty() || '=' !in part) {
            null
        } else {
            ShimCookie(name, part.substringAfter('=').trim(), host, "/")
        }
    }
}

@Composable
private fun ShimRowView(row: ShimRow, onToggle: (Boolean) -> Unit, onEdit: () -> Unit) {
    when (row.type) {
        ShimRowType.TOGGLE -> GroupedSwitchRow(
            title = row.title,
            subtitle = row.subtitle,
            checked = row.checked(),
            onCheckedChange = onToggle,
        )
        ShimRowType.LABEL, ShimRowType.UNSUPPORTED -> GroupedRow(
            title = row.title,
            subtitle = row.subtitle,
            value = row.display(),
            chevron = false,
        )
        else -> GroupedRow(title = row.title, subtitle = row.subtitle, value = row.display(), onClick = onEdit)
    }
}

@Composable
private fun ShimRowDialog(row: ShimRow, onDismissRequest: () -> Unit, onConfirm: (JsonElement) -> Unit) {
    when (row.type) {
        ShimRowType.SELECT -> AlertDialog(
            onDismissRequest = onDismissRequest,
            title = { Text(row.title) },
            text = {
                Column {
                    row.options.forEach { (value, label) ->
                        GroupedRow(
                            title = label,
                            chevron = false,
                            trailing = { if (row.text() == value) IosCheckmark() },
                            onClick = { onConfirm(JsonPrimitive(value)) },
                        )
                    }
                }
            },
            confirmButton = {},
            dismissButton = {
                TextButton(onClick = onDismissRequest) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
        ShimRowType.MULTI_SELECT -> {
            var picked by remember { mutableStateOf(row.selected()) }
            AlertDialog(
                onDismissRequest = onDismissRequest,
                title = { Text(row.title) },
                text = {
                    Column {
                        row.options.forEach { (value, label) ->
                            GroupedRow(
                                title = label,
                                chevron = false,
                                trailing = { if (value in picked) IosCheckmark() },
                                onClick = {
                                    picked = if (value in picked) picked - value else picked + value
                                },
                            )
                        }
                    }
                },
                confirmButton = {
                    TextButton(
                        enabled = picked.size in row.minCount..row.maxCount,
                        onClick = { onConfirm(JsonArray(picked.map(::JsonPrimitive))) },
                    ) { Text(stringResource(MR.strings.action_ok)) }
                },
                dismissButton = {
                    TextButton(onClick = onDismissRequest) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
        else -> {
            val number = row.type == ShimRowType.STEPPER
            var text by remember { mutableStateOf(if (row.secret) "" else row.text()) }
            AlertDialog(
                onDismissRequest = onDismissRequest,
                title = { Text(row.title) },
                text = {
                    IosTextField(
                        value = text,
                        onValueChange = { text = it },
                        singleLine = true,
                        visualTransformation = if (row.secret) {
                            PasswordVisualTransformation()
                        } else {
                            VisualTransformation.None
                        },
                        keyboardOptions = KeyboardOptions(
                            keyboardType = when {
                                number -> KeyboardType.Number
                                row.secret -> KeyboardType.Password
                                else -> KeyboardType.Text
                            },
                        ),
                    )
                },
                confirmButton = {
                    TextButton(
                        onClick = {
                            val value = if (number) {
                                text.toDoubleOrNull()?.coerceIn(row.min, row.max)?.let { JsonPrimitive(it) }
                            } else {
                                JsonPrimitive(text)
                            }
                            if (value != null) onConfirm(value)
                        },
                    ) { Text(stringResource(MR.strings.action_ok)) }
                },
                dismissButton = {
                    TextButton(onClick = onDismissRequest) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
    }
}
