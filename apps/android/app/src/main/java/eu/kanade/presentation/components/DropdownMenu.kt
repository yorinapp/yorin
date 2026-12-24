package eu.kanade.presentation.components

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.PopupProperties
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.ArrowRight
import mihon.icons.materialsymbols.rounded.Check
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.separator
import androidx.compose.material3.DropdownMenu as ComposeDropdownMenu

/**
 * DropdownMenu but overlaps anchor and has width constraints to better
 * match non-Compose implementation.
 */
@Composable
fun DropdownMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    offset: DpOffset = DpOffset(8.dp, (-56).dp),
    scrollState: ScrollState = rememberScrollState(),
    properties: PopupProperties = PopupProperties(focusable = true),
    content: @Composable ColumnScope.() -> Unit,
) {
    ComposeDropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismissRequest,
        modifier = modifier.sizeIn(minWidth = 196.dp, maxWidth = 196.dp),
        offset = offset,
        // iOS context menu: 13 dp corners on the elevated card colour.
        shape = RoundedCornerShape(13.dp),
        containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        tonalElevation = 0.dp,
        shadowElevation = 12.dp,
        scrollState = scrollState,
        properties = properties,
    ) {
        val counter = remember { MenuItemCounter() }
        counter.reset()
        CompositionLocalProvider(LocalMenuItemCounter provides counter) { content() }
    }
}

/** Counts the items of a menu as they compose, so each one knows whether a hairline goes above it. */
internal class MenuItemCounter {
    private var index = 0
    private var skipNext = false

    fun reset() {
        index = 0
        skipNext = false
    }

    fun nextDrawsSeparator(): Boolean {
        val draws = index > 0 && !skipNext
        index++
        skipNext = false
        return draws
    }

    fun groupBreak() {
        skipNext = true
    }
}

private val LocalMenuItemCounter = staticCompositionLocalOf<MenuItemCounter?> { null }

/**
 * An iOS context menu row: the label on the left, the icon on the right (a checkmark [trailingIcon] sits beside
 * it), a hairline above every row but the first and red when [isDestructive].
 */
@Composable
fun DropdownMenuItem(
    text: @Composable () -> Unit,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingIcon: (@Composable () -> Unit)? = null,
    trailingIcon: (@Composable () -> Unit)? = null,
    enabled: Boolean = true,
    isDestructive: Boolean = false,
) {
    val counter = LocalMenuItemCounter.current
    val drawsSeparator = remember { counter?.nextDrawsSeparator() ?: false }
    val separator = MaterialTheme.colorScheme.separator
    val contentColor = if (isDestructive) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface
    Row(
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.4f)
            .then(
                if (drawsSeparator) {
                    Modifier.drawBehind {
                        drawLine(separator, Offset(0f, 0f), Offset(size.width, 0f), strokeWidth = 0.5.dp.toPx())
                    }
                } else {
                    Modifier
                },
            )
            .clickable(enabled = enabled, onClick = onClick)
            .defaultMinSize(minHeight = 44.dp)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CompositionLocalProvider(LocalContentColor provides contentColor) {
            ProvideTextStyle(MaterialTheme.typography.bodyLarge) {
                Box(Modifier.weight(1f)) { text() }
            }
            trailingIcon?.let { Box(Modifier.padding(start = 12.dp).size(22.dp), Alignment.Center) { it() } }
            leadingIcon?.let { Box(Modifier.padding(start = 12.dp).size(22.dp), Alignment.Center) { it() } }
        }
    }
}

/** The thick separator between groups of a menu. */
@Composable
fun MenuGroupDivider() {
    val counter = LocalMenuItemCounter.current
    remember { counter?.groupBreak() }
    Spacer(
        Modifier
            .fillMaxWidth()
            .height(6.dp)
            .background(MaterialTheme.colorScheme.surfaceContainerHighest),
    )
}

/** A menu item's leading icon, tinted like its text as on iOS. */
@Composable
fun MenuIcon(icon: ImageVector, tint: Color = MaterialTheme.colorScheme.onSurface) {
    Icon(imageVector = icon, contentDescription = null, tint = tint)
}

@Composable
fun RadioMenuItem(
    text: @Composable () -> Unit,
    isChecked: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    DropdownMenuItem(
        text = text,
        onClick = onClick,
        trailingIcon = {
            if (isChecked) {
                Icon(
                    imageVector = MaterialSymbols.Rounded.Check,
                    contentDescription = stringResource(MR.strings.selected),
                    tint = MaterialTheme.colorScheme.primary,
                )
            }
        },
        modifier = modifier,
    )
}

@Composable
fun NestedMenuItem(
    text: @Composable () -> Unit,
    children: @Composable ColumnScope.(() -> Unit) -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
) {
    var nestedExpanded by remember { mutableStateOf(false) }
    val closeMenu = { nestedExpanded = false }

    Box {
        DropdownMenuItem(
            text = text,
            onClick = { nestedExpanded = true },
            leadingIcon = icon?.let { { MenuIcon(it) } },
            trailingIcon = {
                Icon(
                    imageVector = MaterialSymbols.AutoMirroredRounded.ArrowRight,
                    contentDescription = null,
                )
            },
        )

        DropdownMenu(
            expanded = nestedExpanded,
            onDismissRequest = closeMenu,
            modifier = modifier,
        ) {
            children(closeMenu)
        }
    }
}
