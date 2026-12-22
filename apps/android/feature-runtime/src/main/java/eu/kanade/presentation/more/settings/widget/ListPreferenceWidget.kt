package eu.kanade.presentation.more.settings.widget

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.ScrollbarLazyColumn
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.TvFocusedRowColors
import tachiyomi.presentation.core.util.TvRowFocus
import tachiyomi.presentation.core.util.rememberAdaptiveListState
import tachiyomi.presentation.core.util.rememberOpening
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvInitialFocus

@Composable
fun <T> ListPreferenceWidget(
    value: T,
    title: String,
    subtitle: String?,
    icon: ImageVector?,
    entries: Map<out T, String>,
    onValueChange: (T) -> Unit,
) {
    var isDialogShown by remember { mutableStateOf(false) }

    TextPreferenceWidget(
        title = title,
        subtitle = if (pickerValue(subtitle) == null) subtitle else null,
        value = pickerValue(subtitle),
        chevron = true,
        icon = icon,
        onPreferenceClick = { isDialogShown = true },
    )

    if (isDialogShown) {
        ListPreferenceDialog(
            title = title,
            value = value,
            entries = entries,
            onValueChange = onValueChange,
            onDismissRequest = { isDialogShown = false },
        )
    }
}

@Composable
fun <T> ListPreferenceDialog(
    title: String?,
    value: T,
    entries: Map<out T, String>,
    onValueChange: (T) -> Unit,
    onDismissRequest: () -> Unit,
    message: String? = null,
) {
    val focusSelected = rememberOpening()
    AlertDialog(
        onDismissRequest = onDismissRequest,
        modifier = Modifier.tvFocusOnEnter(enabled = value !in entries),
        title = title?.let { { Text(text = it) } },
        text = {
            Column {
                if (message != null) PreferenceDialogMessage(message)
                Box(modifier = Modifier.weight(1f, fill = false)) {
                    // On TV the selected entry takes focus, so it has to be composed.
                    val state = rememberAdaptiveListState(entries.keys.indexOf(value))
                    ScrollbarLazyColumn(state = state) {
                        entries.forEach { current ->
                            val isSelected = value == current.key
                            item {
                                DialogRow(
                                    label = current.value,
                                    isSelected = isSelected,
                                    onSelected = {
                                        onValueChange(current.key)
                                        onDismissRequest()
                                    },
                                    modifier = Modifier
                                        .then(tvInitialFocus(isSelected && focusSelected)),
                                )
                            }
                        }
                    }
                    if (state.canScrollBackward) HorizontalDivider(modifier = Modifier.align(Alignment.TopCenter))
                    if (state.canScrollForward) HorizontalDivider(modifier = Modifier.align(Alignment.BottomCenter))
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismissRequest) {
                Text(text = stringResource(MR.strings.action_cancel))
            }
        },
    )
}

@Composable
internal fun PreferenceDialogMessage(message: String) {
    Text(text = message, modifier = Modifier.padding(bottom = 8.dp))
}

@Composable
private fun DialogRow(
    label: String,
    isSelected: Boolean,
    onSelected: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val rowFocus = remember { TvRowFocus() }
    TvFocusedRowColors(rowFocus.focused) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = rowFocus.observe()
                .then(modifier)
                .clip(MaterialTheme.shapes.small)
                .then(rowFocus.fill())
                .selectable(
                    selected = isSelected,
                    onClick = { if (!isSelected) onSelected() },
                )
                .fillMaxWidth()
                .minimumInteractiveComponentSize(),
        ) {
            RadioButton(
                selected = isSelected,
                onClick = null,
            )
            Text(
                text = label,
                style = MaterialTheme.typography.bodyLarge.merge(),
                modifier = Modifier.padding(start = 24.dp),
            )
        }
    }
}
