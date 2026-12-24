package tachiyomi.presentation.core.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.KeyboardActionHandler
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Cancel
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

private val FieldShape = RoundedCornerShape(10.dp)

/**
 * The iOS text field: a 10 dp rounded box on the secondary fill with the hint as a placeholder (no floating
 * label), a clear button while it has text, and the error text under it in the error colour. Call-compatible with
 * the Material `OutlinedTextField` it replaces; [label] is shown as the placeholder when there is none.
 */
@Composable
fun IosTextField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    readOnly: Boolean = false,
    label: (@Composable () -> Unit)? = null,
    placeholder: (@Composable () -> Unit)? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    supportingText: (@Composable () -> Unit)? = null,
    isError: Boolean = false,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
    singleLine: Boolean = false,
    maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    minLines: Int = 1,
) {
    val canClear = enabled && !readOnly && value.isNotEmpty() && singleLine &&
        visualTransformation !is PasswordVisualTransformation
    IosTextFieldFrame(
        modifier = modifier,
        enabled = enabled,
        isError = isError,
        isEmpty = value.isEmpty(),
        placeholder = placeholder ?: label,
        trailing = trailingIcon,
        canClear = canClear,
        onClear = { onValueChange("") },
        supportingText = supportingText,
        singleLine = singleLine,
    ) {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            enabled = enabled,
            readOnly = readOnly,
            textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
            visualTransformation = visualTransformation,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            singleLine = singleLine,
            maxLines = maxLines,
            minLines = minLines,
            modifier = Modifier.weight(1f),
        )
    }
}

/** [IosTextField] on a [TextFieldValue], for call sites that control the selection. */
@Composable
fun IosTextField(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    readOnly: Boolean = false,
    label: (@Composable () -> Unit)? = null,
    placeholder: (@Composable () -> Unit)? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    supportingText: (@Composable () -> Unit)? = null,
    isError: Boolean = false,
    visualTransformation: VisualTransformation = VisualTransformation.None,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
    singleLine: Boolean = false,
    maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    minLines: Int = 1,
) {
    val canClear = enabled && !readOnly && value.text.isNotEmpty() && singleLine &&
        visualTransformation !is PasswordVisualTransformation
    IosTextFieldFrame(
        modifier = modifier,
        enabled = enabled,
        isError = isError,
        isEmpty = value.text.isEmpty(),
        placeholder = placeholder ?: label,
        trailing = trailingIcon,
        canClear = canClear,
        onClear = { onValueChange(TextFieldValue("")) },
        supportingText = supportingText,
        singleLine = singleLine,
    ) {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            enabled = enabled,
            readOnly = readOnly,
            textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
            visualTransformation = visualTransformation,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            singleLine = singleLine,
            maxLines = maxLines,
            minLines = minLines,
            modifier = Modifier.weight(1f),
        )
    }
}

/** [IosTextField] on a [TextFieldState]. */
@Composable
fun IosTextField(
    state: TextFieldState,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    readOnly: Boolean = false,
    inputTransformation: InputTransformation? = null,
    label: (@Composable () -> Unit)? = null,
    placeholder: (@Composable () -> Unit)? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    supportingText: (@Composable () -> Unit)? = null,
    isError: Boolean = false,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    onKeyboardAction: KeyboardActionHandler? = null,
    lineLimits: TextFieldLineLimits = TextFieldLineLimits.Default,
) {
    val singleLine = lineLimits == TextFieldLineLimits.SingleLine
    IosTextFieldFrame(
        modifier = modifier,
        enabled = enabled,
        isError = isError,
        isEmpty = state.text.isEmpty(),
        placeholder = placeholder ?: label,
        trailing = trailingIcon,
        canClear = enabled && !readOnly && state.text.isNotEmpty() && singleLine,
        onClear = { state.clearText() },
        supportingText = supportingText,
        singleLine = singleLine,
    ) {
        BasicTextField(
            state = state,
            enabled = enabled,
            readOnly = readOnly,
            inputTransformation = inputTransformation,
            textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
            keyboardOptions = keyboardOptions,
            onKeyboardAction = onKeyboardAction,
            lineLimits = lineLimits,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun IosTextFieldFrame(
    modifier: Modifier,
    enabled: Boolean,
    isError: Boolean,
    isEmpty: Boolean,
    placeholder: (@Composable () -> Unit)?,
    trailing: (@Composable () -> Unit)?,
    canClear: Boolean,
    onClear: () -> Unit,
    supportingText: (@Composable () -> Unit)?,
    singleLine: Boolean,
    field: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            modifier = Modifier
                .alpha(if (enabled) 1f else 0.5f)
                .clip(FieldShape)
                .background(colors.surfaceContainerHighest)
                .then(if (isError) Modifier.border(1.dp, colors.error, FieldShape) else Modifier)
                .defaultMinSize(minHeight = 44.dp)
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = if (singleLine) Alignment.CenterVertically else Alignment.Top,
        ) {
            Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                if (isEmpty && placeholder != null) {
                    androidx.compose.material3.ProvideTextStyle(MaterialTheme.typography.bodyLarge) {
                        androidx.compose.runtime.CompositionLocalProvider(
                            androidx.compose.material3.LocalContentColor provides colors.onSurfaceVariant,
                        ) { placeholder() }
                    }
                }
                Row { field() }
            }
            if (trailing != null) {
                Box(Modifier.padding(start = 8.dp)) { trailing() }
            } else if (canClear) {
                Icon(
                    imageVector = MaterialSymbols.RoundedFilled.Cancel,
                    contentDescription = stringResource(MR.strings.action_reset),
                    tint = colors.onSurfaceVariant,
                    modifier = Modifier
                        .padding(start = 8.dp)
                        .size(18.dp)
                        .clip(CircleShape)
                        .clickable(onClick = onClear),
                )
            }
        }
        if (supportingText != null) {
            androidx.compose.material3.ProvideTextStyle(MaterialTheme.typography.bodySmall) {
                androidx.compose.runtime.CompositionLocalProvider(
                    androidx.compose.material3.LocalContentColor provides
                        if (isError) colors.error else colors.onSurfaceVariant,
                ) { Box(Modifier.padding(horizontal = 4.dp)) { supportingText() } }
            }
        }
    }
}
