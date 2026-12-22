package mihon.feature.media.switcher

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem

/** "Watching from: TestMedia ▾" above Play: the title's source, switchable. [switching] shows a spinner. */
@Composable
fun WatchingFromPill(
    choices: List<WatchChoice>,
    current: String?,
    switching: Boolean,
    onPick: (WatchChoice) -> Unit,
    modifier: Modifier = Modifier,
) {
    var open by remember { mutableStateOf(false) }
    val picked = choices.firstOrNull { it.key == current }
    val name = picked?.name ?: stringResource(MR.strings.media_watch_all_sources)
    val spoken = stringResource(
        MR.strings.media_watching_from_spoken,
        WatchSourceKind.spoken(name, picked?.kind?.label()),
    )
    Box(modifier) {
        Surface(
            onClick = { if (!switching) open = true },
            modifier = Modifier.semantics { contentDescription = spoken },
            shape = MaterialTheme.shapes.extraLarge,
            color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.92f),
        ) {
            Row(
                modifier = Modifier.padding(start = 14.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                SourceLabel(
                    name,
                    picked?.kind,
                    picked?.icon,
                    text = stringResource(MR.strings.media_watching_from, name),
                    modifier = Modifier.weight(1f, fill = false),
                )
                Spacer(Modifier.width(4.dp))
                if (switching) {
                    CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                } else {
                    Icon(MaterialSymbols.Rounded.KeyboardArrowDown, null, Modifier.size(18.dp))
                }
            }
        }
        YorinDropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            choices.forEach { choice ->
                YorinDropdownMenuItem(
                    label = choice.name,
                    subtitle = choice.kind?.label(),
                    leadingIcon = { SourceIcon(choice.icon, choice.kind) },
                    labelContent = { SourceLabel(choice.name, choice.kind, choice.icon) },
                    trailingIcon = {
                        if (choice.key == current) Icon(MaterialSymbols.Rounded.Check, null)
                    },
                    onClick = {
                        open = false
                        if (choice.key != current) onPick(choice)
                    },
                )
            }
        }
    }
}

/** "Matched: <title> · <source>" under the pill after an automatic AniList match, with "Not right? Choose another". */
@Composable
fun MatchedNote(note: MatchNote, onChooseAnother: () -> Unit, modifier: Modifier = Modifier) {
    Surface(
        shape = MaterialTheme.shapes.extraLarge,
        color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.92f),
        modifier = modifier,
    ) {
        Row(
            modifier = Modifier.padding(start = 14.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                stringResource(MR.strings.media_match_matched, note.match.title, note.match.sourceName),
                style = MaterialTheme.typography.labelMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            TextButton(onClick = onChooseAnother) {
                Text(
                    stringResource(MR.strings.media_match_choose_another),
                    style = MaterialTheme.typography.labelMedium,
                )
            }
        }
    }
}
