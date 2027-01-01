package eu.kanade.presentation.more.settings.widget

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.launch
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Cancel
import mihon.icons.materialsymbols.roundedfilled.Error
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosTextField
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.adaptiveKeyboardOptions
import tachiyomi.presentation.core.util.tvFocusOnEnter

@Composable
fun EditTextPreferenceWidget(
    title: String,
    subtitle: String?,
    icon: ImageVector?,
    value: String,
    onConfirm: suspend (String) -> Boolean,
) {
    var isDialogShown by remember { mutableStateOf(false) }

    TextPreferenceWidget(
        title = title,
        subtitle = if (pickerValue(subtitle?.format(value)) == null) subtitle?.format(value) else null,
        value = pickerValue(subtitle?.format(value)),
        chevron = true,
        icon = icon,
        onPreferenceClick = { isDialogShown = true },
    )

    if (isDialogShown) {
        val scope = rememberCoroutineScope()
        val onDismissRequest = { isDialogShown = false }
        var textFieldValue by rememberSaveable { mutableStateOf(value) }
        AlertDialog(
            onDismissRequest = onDismissRequest,
            modifier = Modifier.tvFocusOnEnter(),
            title = { Text(text = title) },
            text = {
                IosTextField(
                    value = textFieldValue,
                    onValueChange = { textFieldValue = it },
                    trailingIcon = {
                        if (textFieldValue.isBlank()) {
                            Icon(imageVector = MaterialSymbols.RoundedFilled.Error, contentDescription = null)
                        } else {
                            IconButton(onClick = { textFieldValue = "" }) {
                                Icon(imageVector = MaterialSymbols.RoundedFilled.Cancel, contentDescription = null)
                            }
                        }
                    },
                    isError = textFieldValue.isBlank(),
                    keyboardOptions = adaptiveKeyboardOptions(),
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            properties = DialogProperties(
                usePlatformDefaultWidth = true,
            ),
            confirmButton = {
                TextButton(
                    enabled = textFieldValue != value && textFieldValue.isNotBlank(),
                    onClick = {
                        scope.launch {
                            if (onConfirm(textFieldValue)) {
                                onDismissRequest()
                            }
                        }
                    },
                ) {
                    Text(text = stringResource(MR.strings.action_ok))
                }
            },
            dismissButton = {
                TextButton(onClick = onDismissRequest) {
                    Text(text = stringResource(MR.strings.action_cancel))
                }
            },
        )
    }
}
