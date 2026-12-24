package mihon.feature.media.cloudstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import eu.kanade.presentation.components.AdaptiveSheet
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.CloudStreamRepoInfo
import mihon.feature.media.cloudstream.CompanionInstall
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Extension
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.LocalIsTv

/** The CLOUDSTREAM tag, orange as on the approved boards (a darker orange on light themes, for contrast). */
@Composable
fun CloudStreamBadge(modifier: Modifier = Modifier) {
    val dark = MaterialTheme.colorScheme.surface.luminance() < 0.5f
    Text(
        stringResource(MR.strings.cs_badge),
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.Bold,
        color = if (dark) IosColors.Orange else DarkOrange,
        modifier = modifier.clip(RoundedCornerShape(4.dp))
            .background(IosColors.Orange.copy(alpha = 0.16f))
            .padding(horizontal = 5.dp, vertical = 1.dp),
    )
}

private val DarkOrange = Color(0xFFB45309)

@Composable
fun CloudStreamIcon(size: Dp) {
    Box(
        Modifier.size(size).clip(RoundedCornerShape(size * 0.27f)).background(IosColors.Orange.copy(alpha = 0.16f)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            MaterialSymbols.RoundedFilled.Extension,
            contentDescription = null,
            tint = if (MaterialTheme.colorScheme.surface.luminance() < 0.5f) IosColors.Orange else DarkOrange,
            modifier = Modifier.size(size * 0.5f),
        )
    }
}

/**
 * Adding a CloudStream repository without the add-on (`docs/design/cloudstream-companion`): a sheet on phones, a
 * dialog on TV with focus on Install; Back closes either.
 */
@Composable
fun CloudStreamInstallSheet(
    info: CloudStreamRepoInfo,
    install: CompanionInstall,
    error: String?,
    onInstall: () -> Unit,
    onDismiss: () -> Unit,
) {
    val busy = install == CompanionInstall.DOWNLOADING || install == CompanionInstall.INSTALLING
    val count = pluralStringResource(MR.plurals.cs_extensions, info.extensions, info.extensions)
    val failed = install == CompanionInstall.FAILED
    if (LocalIsTv.current) {
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
        AlertDialog(
            onDismissRequest = onDismiss,
            icon = { CloudStreamIcon(60.dp) },
            title = { Text(stringResource(MR.strings.cs_sheet_title)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(MR.strings.cs_sheet_body_tv))
                    Text(
                        "${info.name} · $count",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    error?.let { Text(it, color = IosColors.Red) }
                    if (failed && error == null) CompanionFailureNote()
                }
            },
            confirmButton = {
                Button(onClick = onInstall, enabled = !busy, modifier = Modifier.focusRequester(focus)) {
                    if (busy) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    } else {
                        Text(stringResource(MR.strings.cs_install))
                    }
                }
            },
            dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.cs_not_now)) } },
        )
        return
    }
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            CloudStreamIcon(52.dp)
            Text(stringResource(MR.strings.cs_sheet_title), style = MaterialTheme.typography.titleLarge)
            Text(stringResource(MR.strings.cs_sheet_body), color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                    .background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    Modifier.size(36.dp).clip(RoundedCornerShape(9.dp))
                        .background(MaterialTheme.colorScheme.surfaceContainerHighest),
                    contentAlignment = Alignment.Center,
                ) { Text(info.name.take(1).uppercase()) }
                Column {
                    Text(info.name, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        CloudStreamBadge()
                        Text(
                            count,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
            Step(1, stringResource(MR.strings.cs_step_download))
            Step(2, stringResource(MR.strings.cs_step_added))
            error?.let { Text(it, color = IosColors.Red) }
            if (failed && error == null) CompanionFailureNote()
            Button(onClick = onInstall, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
                if (busy) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text(stringResource(MR.strings.cs_installing_addon), Modifier.padding(start = 8.dp))
                } else {
                    Text(stringResource(MR.strings.cs_install))
                }
            }
            TextButton(onClick = onDismiss, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(MR.strings.cs_not_now))
            }
            Text(
                stringResource(MR.strings.cs_open_source),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

@Composable
private fun Step(number: Int, text: String) {
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(
            Modifier.size(22.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                number.toString(),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.Bold,
            )
        }
        Text(text, style = MaterialTheme.typography.bodyMedium)
    }
}

/**
 * For places that read a link themselves (Extensions › Plugins): reads [link], adds it at once when the add-on is
 * installed, otherwise shows the install sheet. [onDone] runs when the sheet closes or the repository is added.
 */
@Composable
fun CloudStreamLinkHost(link: String, onDone: () -> Unit) {
    val companion = LocalContext.current.appGraph.cloudStreamCompanion
    val state by companion.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val failed = stringResource(MR.strings.cs_add_failed)
    var info by remember(link) { mutableStateOf<CloudStreamRepoInfo?>(null) }
    var error by remember(link) { mutableStateOf<String?>(null) }
    if (state.updateRequired) {
        CloudStreamUpdateGate(onLeave = onDone)
        return
    }
    LaunchedEffect(link) {
        val read = companion.readLink(link)
        when {
            read == null -> error = failed
            state.installed -> try {
                companion.addRepository(read.url)
                onDone()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message ?: failed
            }
            else -> info = read
        }
    }
    val read = info
    if (read != null) {
        CloudStreamInstallSheet(
            info = read,
            install = state.companion,
            error = error,
            onInstall = {
                scope.launch {
                    if (companion.installAndAdd(read.url)) onDone()
                }
            },
            onDismiss = onDone,
        )
    } else if (error != null) {
        AlertDialog(
            onDismissRequest = onDone,
            text = { Text(error.orEmpty()) },
            confirmButton = { TextButton(onClick = onDone) { Text(stringResource(MR.strings.action_ok)) } },
        )
    }
}

/**
 * "CloudStream add-on not installed" with Install, under the add-ons that are paused. While it downloads or installs
 * it says which; when that failed it says so and offers Retry.
 */
@Composable
fun CloudStreamBanner(
    paused: Int,
    install: CompanionInstall,
    sizeLabel: String?,
    onInstall: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val installing = install == CompanionInstall.DOWNLOADING || install == CompanionInstall.INSTALLING
    val failed = install == CompanionInstall.FAILED
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(IosColors.Orange.copy(alpha = 0.14f))
            .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(stringResource(MR.strings.cs_banner_title), fontWeight = FontWeight.SemiBold)
            Text(
                stringResource(
                    MR.strings.cs_banner_paused,
                    pluralStringResource(MR.plurals.cs_paused_count, paused, paused),
                ),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            val line = when {
                failed -> null
                install == CompanionInstall.DOWNLOADING -> stringResource(MR.strings.cs_downloading_addon)
                install == CompanionInstall.INSTALLING -> stringResource(MR.strings.cs_installing_addon)
                else -> sizeLabel?.let { stringResource(MR.strings.cs_banner_size, it) }
            }
            line?.let {
                Text(
                    it,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (failed) CompanionFailureNote(textStyle = MaterialTheme.typography.bodySmall)
        }
        if (installing) {
            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
        } else {
            TextButton(onClick = onInstall) {
                Text(stringResource(if (failed) MR.strings.action_retry else MR.strings.cs_install))
            }
        }
    }
}
