package mihon.feature.sources

import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.tvFocusOnEnter

/** The destructive last row of a server's page: asks first, then [onRemove] forgets the server (the caller leaves). */
@Composable
fun RemoveServerRow(
    name: String,
    message: String,
    onRemove: () -> Unit,
    modifier: Modifier = Modifier,
    title: String = stringResource(MR.strings.jellyfin_remove),
) {
    var asking by rememberSaveable { mutableStateOf(false) }
    GroupedSection(modifier.padding(top = 24.dp)) {
        GroupedRow(
            title = title,
            titleColor = IosColors.Red,
            chevron = false,
            onClick = { asking = true },
        )
    }
    if (asking) {
        AlertDialog(
            isDestructive = true,
            onDismissRequest = { asking = false },
            modifier = Modifier.tvFocusOnEnter(),
            title = { Text(stringResource(MR.strings.jellyfin_remove_title, name)) },
            text = { Text(message) },
            confirmButton = {
                TextButton(onClick = {
                    asking = false
                    onRemove()
                }) { Text(stringResource(MR.strings.jellyfin_remove), color = IosColors.Red) }
            },
            dismissButton = {
                TextButton(onClick = { asking = false }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}
