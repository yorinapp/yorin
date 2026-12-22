package mihon.feature.media.stremio.importer.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import mihon.feature.media.stremio.importer.StremioImporter
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.TvPanelDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter

/** The import flow on a TV: the TV pages' side panel, with D-pad focus moved into it and Back closing it. */
@Composable
internal fun StremioTvDialog(importer: StremioImporter, onClose: () -> Unit) {
    val phase by importer.phase.collectAsStateWithLifecycle()
    val linking = phase is StremioImporter.Phase.Linking
    TvPanelDialog(
        onDismissRequest = {
            if (!importer.isImporting) importer.reset()
            onClose()
        },
        // The link step sets code and QR side by side, so it takes the whole screen.
        modifier = if (linking) Modifier.fillMaxWidth() else Modifier,
    ) {
        Column(Modifier.tvFocusOnEnter().verticalScroll(rememberScrollState())) {
            if (!linking) {
                Text(
                    stringResource(MR.strings.stremio_import_title),
                    style = MaterialTheme.typography.headlineSmall,
                    color = MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.padding(bottom = 16.dp),
                )
            }
            StremioImportBody(importer, onClose)
        }
    }
}
