package mihon.feature.sources

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection

/** First run: no repos are built in, so the page offers three ways in. */
@Composable
fun SourcesEmpty(sources: Int, signedIn: Boolean, onCopy: () -> Unit, onPaste: () -> Unit, onFind: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(top = 24.dp)) {
        Text(
            stringResource(MR.strings.src_empty_title),
            style = MaterialTheme.typography.headlineSmall,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp),
        )
        Text(
            stringResource(MR.strings.src_empty_body),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 8.dp),
        )
        GroupedSection(Modifier.padding(top = 12.dp)) {
            GroupedRow(
                title = stringResource(
                    if (signedIn) MR.strings.src_empty_copy else MR.strings.src_empty_copy_signed_out,
                ),
                subtitle = if (signedIn &&
                    sources > 0
                ) {
                    stringResource(MR.strings.src_empty_copy_detail, sources)
                } else {
                    null
                },
                onClick = onCopy,
            )
        }
        GroupedSection(Modifier.padding(top = 12.dp)) {
            GroupedRow(
                title = stringResource(MR.strings.src_empty_paste),
                subtitle = stringResource(MR.strings.src_empty_paste_detail),
                onClick = onPaste,
            )
        }
        GroupedSection(Modifier.padding(top = 12.dp)) {
            GroupedRow(
                title = stringResource(MR.strings.src_empty_find),
                subtitle = stringResource(MR.strings.src_empty_find_detail),
                onClick = onFind,
            )
        }
    }
}
