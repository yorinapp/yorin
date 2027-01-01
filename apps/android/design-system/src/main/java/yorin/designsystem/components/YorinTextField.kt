package yorin.designsystem.components

import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import tachiyomi.presentation.core.util.tvSliderKeys
import yorin.designsystem.theme.LocalDeviceCapabilities
import yorin.designsystem.theme.YorinFocusIndication

@Composable
fun YorinTextField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    readOnly: Boolean = false,
    label: String? = null,
    placeholder: (@Composable () -> Unit)? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    supportingText: (@Composable () -> Unit)? = null,
    isError: Boolean = false,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    singleLine: Boolean = true,
    maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    imeAction: ImeAction = ImeAction.Done,
    keyboardOptions: KeyboardOptions = KeyboardOptions(imeAction = imeAction),
    onSubmit: (String) -> Unit = {},
) {
    val tv = LocalDeviceCapabilities.current.isDpad
    val keyboard = LocalSoftwareKeyboardController.current
    val source = remember { MutableInteractionSource() }
    val focus = if (tv && enabled) {
        Modifier.tvSliderKeys().onPreviewKeyEvent { event ->
            when (event.key) {
                Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                    if (event.type == KeyEventType.KeyUp && !event.nativeKeyEvent.isCanceled) keyboard?.show()
                    true
                }
                else -> false
            }
        }.indication(source, YorinFocusIndication()).padding(5.dp)
    } else {
        Modifier
    }
    val submit = {
        keyboard?.hide()
        onSubmit(value)
    }
    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = modifier.then(focus),
        label = label?.let { { Text(it) } },
        placeholder = placeholder,
        trailingIcon = trailingIcon,
        supportingText = supportingText,
        isError = isError,
        visualTransformation = visualTransformation,
        enabled = enabled,
        readOnly = readOnly,
        singleLine = singleLine,
        maxLines = maxLines,
        shape = YorinControlShape,
        interactionSource = source,
        keyboardOptions = keyboardOptions.copy(showKeyboardOnFocus = !tv),
        keyboardActions = KeyboardActions(onDone = { submit() }, onSearch = { submit() }),
    )
}
