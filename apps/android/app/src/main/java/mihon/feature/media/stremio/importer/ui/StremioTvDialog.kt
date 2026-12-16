package mihon.feature.media.stremio.importer.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import mihon.feature.media.stremio.importer.StremioImporter
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.tvFocusOnEnter

/**
 * The import flow on a TV: a card over the settings, with D-pad focus moved into it and Back closing it. The link
 * step is wide (code and QR side by side); the other steps are a narrow card.
 */
@Composable
internal fun StremioTvDialog(importer: StremioImporter, onClose: () -> Unit) {
    val phase by importer.phase.collectAsStateWithLifecycle()
    val linking = phase is StremioImporter.Phase.Linking
    Dialog(
        onDismissRequest = {
            if (!importer.isImporting) importer.reset()
            onClose()
        },
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Column(
            Modifier
                .fillMaxWidth(if (linking) 0.72f else 0.5f)
                .widthIn(max = if (linking) 1360.dp else 720.dp)
                .heightIn(max = 880.dp)
                .clip(RoundedCornerShape(32.dp))
                .background(MaterialTheme.colorScheme.card)
                .tvFocusOnEnter()
                .verticalScroll(rememberScrollState())
                .padding(if (linking) 0.dp else 24.dp),
        ) {
            if (!linking) {
                Text(
                    stringResource(MR.strings.stremio_import_title),
                    style = MaterialTheme.typography.headlineMedium,
                    fontWeight = FontWeight.ExtraBold,
                    modifier = Modifier.padding(start = 20.dp, top = 8.dp, bottom = 12.dp),
                )
            }
            StremioImportBody(importer, onClose)
        }
    }
}
