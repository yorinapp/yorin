package yorin.designsystem.components

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.MenuItemColors
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import yorin.designsystem.theme.LocalDeviceCapabilities

@Composable
fun YorinDropdownMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    offset: DpOffset = DpOffset(0.dp, 0.dp),
    touchWidth: Dp? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    if (LocalDeviceCapabilities.current.isTouch) {
        DropdownMenu(
            expanded = expanded,
            onDismissRequest = onDismissRequest,
            modifier = if (touchWidth != null) {
                modifier.sizeIn(minWidth = touchWidth, maxWidth = touchWidth)
            } else {
                modifier
            },
            offset = offset,
            containerColor = MaterialTheme.colorScheme.surfaceContainer.copy(alpha = 1f),
            content = content,
        )
    } else if (expanded) {
        YorinSheet(onDismissRequest, modifier.verticalScroll(rememberScrollState()), content = content)
    }
}

@Composable
fun YorinDropdownMenuItem(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    selected: Boolean? = null,
    subtitle: String? = null,
    labelContent: (@Composable () -> Unit)? = null,
    leadingIcon: (@Composable () -> Unit)? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    colors: MenuItemColors = MenuDefaults.itemColors(),
) {
    val leading: (@Composable () -> Unit)? = leadingIcon ?: selected?.let {
        { RadioButton(selected = it, onClick = null, enabled = enabled) }
    }
    val selectionModifier = if (selected != null) {
        modifier.semantics { this.selected = selected }
    } else {
        modifier
    }
    if (LocalDeviceCapabilities.current.isDpad) {
        YorinRow(
            title = label,
            onClick = onClick,
            modifier = selectionModifier,
            subtitle = subtitle,
            enabled = enabled,
            leading = leading,
            trailing = trailingIcon,
        )
    } else {
        DropdownMenuItem(
            text = labelContent ?: { Text(label) },
            onClick = onClick,
            modifier = selectionModifier,
            enabled = enabled,
            leadingIcon = if (labelContent != null) null else leading,
            trailingIcon = trailingIcon,
            colors = colors,
        )
    }
}
