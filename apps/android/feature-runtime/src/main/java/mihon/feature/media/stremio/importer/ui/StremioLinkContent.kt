package mihon.feature.media.stremio.importer.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.tachiyomi.util.system.openInBrowser
import mihon.feature.media.stremio.importer.StremioLinkCode
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Hub
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.card
import yorin.designsystem.components.qrImageBitmap
import yorin.designsystem.theme.LocalDeviceCapabilities

/** The code, its QR and "Open stremio.com" on a phone; code and QR side by side with Cancel focused on a TV. */
@Composable
internal fun StremioLinkContent(link: StremioLinkCode, onCancel: () -> Unit) {
    val qr = remember(link.link) { qrImageBitmap(link.link) }
    val caps = LocalDeviceCapabilities.current
    val context = LocalContext.current
    if (caps.hasBrowser && remember { !StremioImportDemo.forcesTv(context) }) {
        PhoneLink(link, qr)
    } else {
        TvLink(link, qr, onCancel)
    }
}

@Composable
private fun PhoneLink(link: StremioLinkCode, qr: ImageBitmap) {
    val context = LocalContext.current
    Column(
        Modifier.fillMaxWidth().padding(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(
            Modifier.size(54.dp).clip(RoundedCornerShape(14.dp)).background(stremioAccentText().copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(MaterialSymbols.Rounded.Hub, contentDescription = null, tint = stremioAccentText())
        }
        Text(
            stringResource(MR.strings.stremio_link_title),
            style = MaterialTheme.typography.headlineSmall,
            fontWeight = FontWeight.ExtraBold,
        )
        Text(
            stringResource(MR.strings.stremio_link_steps),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        CodeTiles(link.code, tile = 60.dp, size = 34.sp)
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            QrBox(qr, 130.dp)
            Text(
                stringResource(MR.strings.stremio_scan),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        StremioPrimaryButton(stringResource(MR.strings.stremio_open), onClick = { context.openInBrowser(link.link) })
        Waiting(withNote = true)
        Text(
            stringResource(MR.strings.stremio_not_affiliated),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 24.dp),
        )
    }
}

@Composable
private fun TvLink(link: StremioLinkCode, qr: ImageBitmap, onCancel: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 72.dp, vertical = 56.dp),
        horizontalArrangement = Arrangement.spacedBy(56.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(20.dp)) {
            Text(
                stringResource(MR.strings.stremio_import_title),
                style = MaterialTheme.typography.displaySmall,
                fontWeight = FontWeight.ExtraBold,
            )
            val steps = stringResource(MR.strings.stremio_link_steps_tv)
            val bold = SpanStyle(fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onSurface)
            Text(
                buildAnnotatedString {
                    val at = steps.indexOf(LINK_HOST)
                    if (at < 0) {
                        append(steps)
                    } else {
                        append(steps.substring(0, at))
                        withStyle(bold) { append(LINK_HOST) }
                        append(steps.substring(at + LINK_HOST.length))
                    }
                },
                style = MaterialTheme.typography.titleLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            CodeTiles(link.code, tile = 88.dp, size = 48.sp, fill = MaterialTheme.colorScheme.surfaceContainerHighest)
            Waiting(withNote = false)
            var focused by remember { mutableStateOf(false) }
            Button(
                onClick = onCancel,
                modifier = Modifier
                    .onFocusChanged { focused = it.isFocused }
                    .border(if (focused) 4.dp else 0.dp, Color.White, RoundedCornerShape(28.dp))
                    .defaultMinSize(minWidth = 160.dp, minHeight = 56.dp),
                shape = RoundedCornerShape(28.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                    contentColor = MaterialTheme.colorScheme.onSurface,
                ),
            ) {
                Text(stringResource(MR.strings.action_cancel), style = MaterialTheme.typography.titleMedium)
            }
            Text(
                stringResource(MR.strings.stremio_not_affiliated),
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
            QrBox(qr, 360.dp)
            Text(
                stringResource(MR.strings.stremio_scan_tv),
                style = MaterialTheme.typography.titleMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

private const val LINK_HOST = "link.stremio.com"

@Composable
private fun CodeTiles(code: String, tile: Dp, size: TextUnit, fill: Color = MaterialTheme.colorScheme.card) {
    val spoken = stringResource(MR.strings.stremio_link_code_description, code.toList().joinToString(" "))
    Row(
        Modifier.semantics(mergeDescendants = true) { contentDescription = spoken },
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        code.forEach { character ->
            Box(
                Modifier
                    .size(width = tile, height = tile * 1.13f)
                    .clip(RoundedCornerShape(14.dp))
                    .background(fill)
                    .clearAndSetSemantics {},
                contentAlignment = Alignment.Center,
            ) {
                Text(character.toString(), fontSize = size, fontWeight = FontWeight.ExtraBold)
            }
        }
    }
}

@Composable
private fun QrBox(qr: ImageBitmap, size: Dp) {
    Box(Modifier.clip(RoundedCornerShape(12.dp)).background(Color.White).padding(10.dp)) {
        Image(qr, contentDescription = null, filterQuality = FilterQuality.None, modifier = Modifier.size(size))
    }
}

@Composable
private fun Waiting(withNote: Boolean) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = stremioAccentText())
            Text(
                stringResource(MR.strings.stremio_waiting),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (withNote) {
            Text(
                stringResource(MR.strings.stremio_code_lasts),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
