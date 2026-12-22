package tachiyomi.presentation.core.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchColors
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import tachiyomi.presentation.core.theme.IosDefaults
import tachiyomi.presentation.core.theme.SettingsIcon
import tachiyomi.presentation.core.util.TvFocusedRowColors
import tachiyomi.presentation.core.util.TvRowFocus
import tachiyomi.presentation.core.util.tvFocusKey
import yorin.designsystem.theme.YorinFocusTokens

/**
 * A row of an inset-grouped list, as in the iOS Settings app: an optional coloured icon, title and
 * subtitle, a trailing value and a disclosure chevron when it opens a page.
 */
@Composable
fun GroupedRow(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    iconColor: Color = MaterialTheme.colorScheme.primary,
    leading: (@Composable () -> Unit)? = null,
    value: String? = null,
    chevron: Boolean = true,
    trailing: (@Composable () -> Unit)? = null,
    titleColor: Color = MaterialTheme.colorScheme.onSurface,
    subtitleColor: Color = MaterialTheme.colorScheme.onSurfaceVariant,
    onClick: (() -> Unit)? = null,
) {
    val rowFocus = remember { TvRowFocus() }
    val focused = rowFocus.focused
    val colors = MaterialTheme.colorScheme
    // Custom colours (a red Remove) stay; the theme's own turn dark on the focused row's light fill.
    val titleTint = if (focused && titleColor == colors.onSurface) YorinFocusTokens.FocusContent else titleColor
    val subtitleTint = if (focused && subtitleColor == colors.onSurfaceVariant) {
        YorinFocusTokens.FocusContentVariant
    } else {
        subtitleColor
    }
    TvFocusedRowColors(focused) {
        Row(
            modifier = rowFocus.observe()
                .then(modifier)
                .fillMaxWidth()
                .then(rowFocus.fill())
                .then(if (onClick != null) Modifier.tvFocusKey(title).clickable(onClick = onClick) else Modifier)
                .defaultMinSize(minHeight = 48.dp)
                .padding(horizontal = 16.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (leading != null) {
                leading()
                Spacer(Modifier.width(14.dp))
            } else if (icon != null) {
                SettingsIcon(icon = icon, color = iconColor)
                Spacer(Modifier.width(14.dp))
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(1.dp),
            ) {
                Text(
                    text = title,
                    style = MaterialTheme.typography.bodyLarge,
                    color = titleTint,
                )
                if (subtitle != null) {
                    Text(
                        text = subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = subtitleTint,
                    )
                }
            }
            if (value != null) {
                Text(
                    text = value,
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(start = 8.dp),
                )
            }
            trailing?.invoke()
            if (chevron && onClick != null) {
                Icon(
                    imageVector = MaterialSymbols.Rounded.ChevronRight,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f),
                    modifier = Modifier
                        .padding(start = 4.dp)
                        .size(22.dp),
                )
            }
        }
    }
}

/** A [GroupedRow] with an iOS style switch. */
@Composable
fun GroupedSwitchRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    iconColor: Color = MaterialTheme.colorScheme.primary,
    enabled: Boolean = true,
) {
    GroupedRow(
        title = title,
        subtitle = subtitle,
        icon = icon,
        iconColor = iconColor,
        chevron = false,
        modifier = modifier.clickable(enabled = enabled, role = Role.Switch) { onCheckedChange(!checked) },
        trailing = {
            IosSwitch(
                checked = checked,
                onCheckedChange = null,
                enabled = enabled,
                modifier = Modifier.padding(start = 8.dp),
            )
        },
    )
}

/** A Material switch coloured as the iOS one: accent track when on, grey track and white thumb otherwise. */
@Composable
fun IosSwitch(
    checked: Boolean,
    onCheckedChange: ((Boolean) -> Unit)?,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange,
        modifier = modifier,
        enabled = enabled,
        colors = iosSwitchColors(),
        thumbContent = null,
    )
}

/**
 * White thumb on the accent track, except on a light accent (dark themes such as Monochrome, Yin & Yang or the
 * pastel palettes), where a white thumb vanished into the track and the switch read as a flat white box: there
 * the thumb takes the palette's `onPrimary`, which contrasts with that accent.
 */
@Composable
private fun iosSwitchColors(): SwitchColors {
    val scheme = MaterialTheme.colorScheme
    val lightTrack = scheme.primary.luminance() > LIGHT_TRACK_LUMINANCE
    return SwitchDefaults.colors(
        checkedThumbColor = if (lightTrack) scheme.onPrimary else Color.White,
        checkedTrackColor = scheme.primary,
        checkedBorderColor = Color.Transparent,
        uncheckedThumbColor = Color.White,
        uncheckedTrackColor = scheme.onSurface.copy(alpha = 0.14f),
        uncheckedBorderColor = Color.Transparent,
    )
}

private const val LIGHT_TRACK_LUMINANCE = 0.4f

/** Hairline between rows inside a [tachiyomi.presentation.core.theme.GroupedSection]. */
@Composable
fun GroupedDivider(startInset: androidx.compose.ui.unit.Dp = IosDefaults.IconRowSeparatorInset) {
    androidx.compose.material3.HorizontalDivider(
        modifier = Modifier.padding(start = startInset),
        thickness = 0.5.dp,
        color = MaterialTheme.colorScheme.outlineVariant,
    )
}
