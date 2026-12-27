package eu.kanade.presentation.more.settings.screen.browse.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosTextField
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.adaptiveKeyboardOptions
import tachiyomi.presentation.core.util.tvFocusOnEnter

@Composable
fun ExtensionStoreCreateDialog(
    onDismissRequest: () -> Unit,
    onCreate: (String) -> Unit,
    storeIndexUrls: Set<String>,
    processing: Boolean,
    errorMessage: String?,
) {
    var indexUrl by rememberSaveable { mutableStateOf("") }
    val storeAlreadyExists = indexUrl in storeIndexUrls

    val focusRequester = remember { FocusRequester() }
    var showsWhatToAdd by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismissRequest,
        modifier = Modifier.tvFocusOnEnter(),
        title = {
            Text(text = stringResource(MR.strings.extensionStoresScreen_addStore_title))
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                ExtensionStoreUrlField(
                    value = indexUrl,
                    onValueChange = { indexUrl = it },
                    focusRequester = focusRequester,
                    storeAlreadyExists = storeAlreadyExists,
                    errorMessage = errorMessage,
                )
                // "What can I add here?": folded by default, so the dialog stays small.
                Text(
                    text = (if (showsWhatToAdd) "▾ " else "▸ ") + stringResource(MR.strings.repo_what_to_add_title),
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.clickable { showsWhatToAdd = !showsWhatToAdd },
                )
                if (showsWhatToAdd) {
                    Text(
                        text = stringResource(MR.strings.repo_what_to_add_android),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = { onCreate(indexUrl) },
                enabled = !processing && indexUrl.isNotEmpty() && !storeAlreadyExists,
            ) {
                Text(
                    text = stringResource(
                        resource = if (processing) {
                            MR.strings.extensionStoresScreen_addStore_processing
                        } else {
                            MR.strings.action_add
                        },
                    ),
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismissRequest) {
                Text(text = stringResource(MR.strings.action_cancel))
            }
        },
    )

    LaunchedEffect(focusRequester) {
        focusRequester.requestFocus()
    }
}

@Composable
private fun ExtensionStoreUrlField(
    value: String,
    onValueChange: (String) -> Unit,
    focusRequester: FocusRequester,
    storeAlreadyExists: Boolean,
    errorMessage: String?,
) {
    IosTextField(
        modifier = Modifier
            .fillMaxWidth()
            .focusRequester(focusRequester),
        value = value,
        onValueChange = onValueChange,
        label = { Text(stringResource(MR.strings.extensionStoresScreen_addStoreInput_inputLabel)) },
        supportingText = {
            val msgRes = if (storeAlreadyExists) {
                MR.strings.extensionStoresScreen_addStore_alreadyExists
            } else {
                MR.strings.information_required_plain
            }
            Text(text = errorMessage ?: stringResource(msgRes))
        },
        isError = errorMessage != null || storeAlreadyExists,
        keyboardOptions = adaptiveKeyboardOptions(keyboardType = KeyboardType.Uri),
        singleLine = true,
    )
}

@Composable
fun ExtensionStoreDeleteDialog(
    onDismissRequest: () -> Unit,
    onDelete: () -> Unit,
    storeName: String,
    storeIndexUrl: String,
) {
    AlertDialog(
        isDestructive = true,
        onDismissRequest = onDismissRequest,
        modifier = Modifier.tvFocusOnEnter(),
        title = {
            Text(text = stringResource(MR.strings.extensionStoresScreen_deleteStore_title))
        },
        text = {
            Text(text = stringResource(MR.strings.extensionStoresScreen_deleteStore_body, storeName, storeIndexUrl))
        },
        confirmButton = {
            TextButton(onClick = {
                onDelete()
                onDismissRequest()
            }) {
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

@Composable
fun ExtensionStoreConfirmDialog(
    onDismissRequest: () -> Unit,
    onCreate: () -> Unit,
    storeIndexUrl: String,
    storeAlreadyExists: Boolean,
    processing: Boolean,
    errorMessage: String?,
) {
    AlertDialog(
        onDismissRequest = onDismissRequest,
        modifier = Modifier.tvFocusOnEnter(),
        title = {
            Text(text = stringResource(MR.strings.extensionStoresScreen_addStore_title))
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(text = stringResource(MR.strings.extensionStoresScreen_addStoreDeeplink_bodyText))
                IosTextField(
                    modifier = Modifier.fillMaxWidth(),
                    value = storeIndexUrl,
                    onValueChange = {},
                    singleLine = false,
                    readOnly = true,
                    supportingText = when {
                        storeAlreadyExists -> {
                            {
                                Text(text = stringResource(MR.strings.extensionStoresScreen_addStore_alreadyExists))
                            }
                        }
                        errorMessage != null -> {
                            {
                                Text(text = errorMessage)
                            }
                        }
                        else -> null
                    },
                    isError = errorMessage != null || storeAlreadyExists,
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onCreate, enabled = !storeAlreadyExists && !processing) {
                Text(
                    text = stringResource(
                        resource = if (processing) {
                            MR.strings.extensionStoresScreen_addStore_processing
                        } else {
                            MR.strings.action_add
                        },
                    ),
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismissRequest) {
                Text(text = stringResource(MR.strings.action_cancel))
            }
        },
    )
}
