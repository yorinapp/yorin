package tachiyomi.presentation.core.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.FlowRowScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalRippleConfiguration
import androidx.compose.material3.LocalRippleThemeConfiguration
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RippleConfiguration
import androidx.compose.material3.RippleDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.PreviewLightDark
import androidx.compose.ui.unit.dp
import dev.icerock.moko.resources.StringResource
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.rounded.KeyboardArrowUp
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.TriState
import tachiyomi.core.common.preference.toggle
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.DISABLED_ALPHA
import tachiyomi.presentation.core.components.material.Slider
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.separator
import tachiyomi.presentation.core.util.TvFocusedRowColors
import tachiyomi.presentation.core.util.TvRowFocus
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.secondaryItemAlpha
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.components.YorinTextField
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.isDpadInput

object SettingsItemsPaddings {
    val Horizontal = 24.dp
    val Vertical = 10.dp
}

@Composable
fun HeadingItem(labelRes: StringResource) {
    HeadingItem(stringResource(labelRes))
}

@Composable
fun HeadingItem(text: String) {
    // iOS section header: grey, sentence case, a little above the rows it titles.
    Text(
        text = text,
        style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier
            .fillMaxWidth()
            .semantics { heading() }
            .padding(
                start = SettingsItemsPaddings.Horizontal,
                end = SettingsItemsPaddings.Horizontal,
                top = 16.dp,
                bottom = 6.dp,
            ),
    )
}

@Composable
fun SortItem(label: String, sortDescending: Boolean?, onClick: () -> Unit) {
    val arrowIcon = when (sortDescending) {
        true -> MaterialSymbols.Rounded.KeyboardArrowDown
        false -> MaterialSymbols.Rounded.KeyboardArrowUp
        null -> null
    }

    BaseSortItem(
        label = label,
        icon = arrowIcon,
        onClick = onClick,
    )
}

@Composable
fun BaseSortItem(label: String, icon: ImageVector?, onClick: () -> Unit) {
    IosOptionRow(
        label = label,
        onClick = onClick,
        trailing = {
            if (icon != null) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(20.dp),
                )
            }
        },
    )
}

@Composable
fun CheckboxItem(label: String, pref: Preference<Boolean>) {
    val checked by pref.collectAsState()
    CheckboxItem(
        label = label,
        checked = checked,
        onClick = { pref.toggle() },
    )
}

@Composable
fun CheckboxItem(label: String, checked: Boolean, subtitle: String? = null, onClick: () -> Unit) {
    IosOptionRow(
        label = label,
        subtitle = subtitle,
        onClick = onClick,
        trailing = { if (checked) IosCheckmark() },
        stateDescription = checked,
    )
}

@Composable
fun RadioItem(label: String, selected: Boolean, onClick: () -> Unit) {
    IosOptionRow(
        label = label,
        onClick = onClick,
        trailing = { if (selected) IosCheckmark() },
        stateDescription = selected,
    )
}

@Composable
fun SliderItem(
    value: Int,
    valueRange: IntProgression,
    label: String,
    onChange: (Int) -> Unit,
    steps: Int = with(valueRange) { (last - first) - 1 },
    valueString: String = value.toString(),
    labelStyle: TextStyle = MaterialTheme.typography.bodyMedium,
    pillColor: Color = MaterialTheme.colorScheme.surfaceContainerHigh,
) {
    BaseSliderItem(
        value = value,
        valueRange = valueRange,
        steps = steps,
        title = label,
        valueString = valueString,
        onChange = onChange,
        titleStyle = labelStyle,
        pillColor = pillColor,
        modifier = Modifier.padding(
            horizontal = SettingsItemsPaddings.Horizontal,
            vertical = SettingsItemsPaddings.Vertical,
        ),
    )
}

@Composable
fun BaseSliderItem(
    value: Int,
    valueRange: IntProgression,
    title: String,
    onChange: (Int) -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    steps: Int = with(valueRange) { (last - first) - 1 },
    valueString: String = value.toString(),
    titleStyle: TextStyle = MaterialTheme.typography.titleLarge,
    subtitleStyle: TextStyle = MaterialTheme.typography.bodySmall,
    pillColor: Color = MaterialTheme.colorScheme.surfaceContainerHigh,
) {
    val haptic = LocalHapticFeedback.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .then(modifier),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(MaterialTheme.padding.small),
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = titleStyle,
                )
                if (subtitle != null) {
                    Text(
                        text = subtitle,
                        style = subtitleStyle,
                        modifier = Modifier.secondaryItemAlpha(),
                    )
                }
            }
            Pill(
                text = valueString,
                style = MaterialTheme.typography.bodyMedium,
                color = pillColor,
            )
        }
        Slider(
            value = value,
            onValueChange = f@{
                if (it == value) return@f
                onChange(it)
                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            },
            valueRange = valueRange,
            steps = steps,
        )
    }
}

@Composable
@PreviewLightDark
fun SliderItemPreview() {
    MaterialTheme(if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
        var value by remember { mutableIntStateOf(0) }
        Surface {
            BaseSliderItem(
                value = value,
                valueRange = 0..10,
                title = "Item per row",
                valueString = if (value == 0) "Auto" else value.toString(),
                onChange = { value = it },
                modifier = Modifier.padding(
                    horizontal = SettingsItemsPaddings.Horizontal,
                    vertical = SettingsItemsPaddings.Vertical,
                ),
            )
        }
    }
}

@Composable
fun SelectItem(
    label: String,
    options: Array<out Any?>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
) {
    if (isDpadInput) {
        TvSelectItem(label, options, selectedIndex, onSelect)
        return
    }
    var expanded by remember { mutableStateOf(false) }
    Box {
        IosOptionRow(
            label = label,
            onClick = { expanded = true },
            trailing = {
                Text(
                    text = options.getOrNull(selectedIndex)?.toString().orEmpty(),
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                )
                Icon(
                    imageVector = MaterialSymbols.Rounded.KeyboardArrowDown,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(20.dp),
                )
            },
        )

        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
        ) {
            options.forEachIndexed { index, text ->
                DropdownMenuItem(
                    text = { Text(text.toString()) },
                    onClick = {
                        onSelect(index)
                        expanded = false
                    },
                )
            }
        }
    }
}

/** On TV a row with the current choice, opening the choices in a side panel as the TV pages' pickers do. */
@Composable
private fun TvSelectItem(label: String, options: Array<out Any?>, selectedIndex: Int, onSelect: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    IosOptionRow(
        label = label,
        subtitle = options.getOrNull(selectedIndex)?.toString(),
        onClick = { open = true },
    )
    if (!open) return
    AlertDialog(
        onDismissRequest = { open = false },
        title = { Text(label) },
        text = {
            LazyColumn(state = rememberLazyListState(selectedIndex.coerceAtLeast(0))) {
                itemsIndexed(options) { index, option ->
                    IosOptionRow(
                        label = option.toString(),
                        trailing = { if (index == selectedIndex) IosCheckmark() },
                        stateDescription = index == selectedIndex,
                        onClick = {
                            onSelect(index)
                            open = false
                        },
                        modifier = tvInitialFocus(index == selectedIndex),
                    )
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { open = false }) { Text(stringResource(MR.strings.action_cancel)) }
        },
    )
}

@Composable
fun TriStateItem(
    label: String,
    state: TriState,
    enabled: Boolean = true,
    onClick: ((TriState) -> Unit)?,
) {
    val active = enabled && onClick != null
    IosOptionRow(
        label = label,
        enabled = active,
        stateDescription = state != TriState.DISABLED,
        onClick = {
            when (state) {
                TriState.DISABLED -> onClick?.invoke(TriState.ENABLED_IS)
                TriState.ENABLED_IS -> onClick?.invoke(TriState.ENABLED_NOT)
                TriState.ENABLED_NOT -> onClick?.invoke(TriState.DISABLED)
            }
        },
        trailing = {
            when (state) {
                TriState.DISABLED -> Unit
                TriState.ENABLED_IS -> IosCheckmark(
                    tint = if (onClick == null) {
                        MaterialTheme.colorScheme.onSurface.copy(alpha = DISABLED_ALPHA)
                    } else {
                        MaterialTheme.colorScheme.primary
                    },
                )
                TriState.ENABLED_NOT -> Icon(
                    imageVector = MaterialSymbols.Rounded.Close,
                    contentDescription = null,
                    tint = if (onClick == null) {
                        MaterialTheme.colorScheme.onSurface.copy(alpha = DISABLED_ALPHA)
                    } else {
                        MaterialTheme.colorScheme.error
                    },
                    modifier = Modifier.size(20.dp),
                )
            }
        },
    )
}

@Composable
fun TextItem(label: String, value: String, onChange: (String) -> Unit) {
    if (isDpadInput) {
        YorinTextField(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = SettingsItemsPaddings.Horizontal, vertical = 4.dp),
            label = label,
            value = value,
            onValueChange = onChange,
            singleLine = true,
        )
    } else {
        IosTextField(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = SettingsItemsPaddings.Horizontal, vertical = 4.dp),
            label = { Text(label) },
            value = value,
            onValueChange = onChange,
            singleLine = true,
        )
    }
}

@Composable
fun SettingsChipRow(labelRes: StringResource, content: @Composable FlowRowScope.() -> Unit) {
    Column {
        HeadingItem(labelRes)
        TvFocusRing {
            FlowRow(
                modifier = Modifier.padding(
                    start = SettingsItemsPaddings.Horizontal,
                    top = 0.dp,
                    end = SettingsItemsPaddings.Horizontal,
                    bottom = SettingsItemsPaddings.Vertical,
                ),
                horizontalArrangement = Arrangement.spacedBy(MaterialTheme.padding.small),
                content = content,
            )
        }
    }
}

/**
 * On TV a focused chip or button gets a ring in its shape: the default focus layer looks just like a selected chip's
 * fill, and barely shows on a tonal button.
 */
@Composable
fun TvFocusRing(content: @Composable () -> Unit) {
    if (!isDpadInput) {
        content()
        return
    }
    CompositionLocalProvider(
        LocalRippleThemeConfiguration provides RippleDefaults.InsetFocusRingThemeConfiguration,
        LocalRippleConfiguration provides RippleConfiguration(
            focus = RippleConfiguration.Focus.InsetRing(
                outerStrokeColor = YorinFocusTokens.FocusRingColor,
                innerStrokeColor = YorinFocusTokens.FocusRingHairline,
            ),
            color = YorinFocusTokens.FocusRingColor,
        ),
        content = content,
    )
}

@Composable
fun SettingsIconGrid(labelRes: StringResource, content: LazyGridScope.() -> Unit) {
    Column {
        HeadingItem(labelRes)
        LazyVerticalGrid(
            columns = GridCells.Adaptive(128.dp),
            modifier = Modifier.padding(
                start = SettingsItemsPaddings.Horizontal,
                end = SettingsItemsPaddings.Horizontal,
                bottom = SettingsItemsPaddings.Vertical,
            ),
            verticalArrangement = Arrangement.spacedBy(MaterialTheme.padding.extraSmall),
            horizontalArrangement = Arrangement.spacedBy(MaterialTheme.padding.small),
            content = content,
        )
    }
}

/** The trailing tick of a selected iOS option row. */
@Composable
fun IosCheckmark(tint: Color = MaterialTheme.colorScheme.primary) {
    Icon(
        imageVector = MaterialSymbols.Rounded.Check,
        contentDescription = stringResource(MR.strings.selected),
        tint = tint,
        modifier = Modifier.size(22.dp),
    )
}

/**
 * An iOS list row inside a sheet: the label (and optional subtitle) leading, the state ([trailing]: a
 * checkmark, an xmark or a sort chevron) trailing, a hairline under it.
 */
@Composable
fun IosOptionRow(
    label: String,
    onClick: (() -> Unit)?,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    enabled: Boolean = true,
    stateDescription: Boolean? = null,
    leading: (@Composable () -> Unit)? = null,
    trailing: @Composable () -> Unit = {},
) {
    val group = LocalOptionGroup.current
    val drawsSeparator = remember { group?.nextDrawsSeparator() ?: false }
    val separator = MaterialTheme.colorScheme.separator
    val rowFocus = remember { TvRowFocus() }
    TvFocusedRowColors(rowFocus.focused) {
        Column(
            modifier = rowFocus.observe()
                .then(modifier)
                .then(rowFocus.fill())
                .fillMaxWidth()
                .then(if (onClick != null) Modifier.clickable(enabled = enabled, onClick = onClick) else Modifier)
                .semantics(mergeDescendants = true) {
                    if (stateDescription != null) selected = stateDescription
                },
        ) {
            if (drawsSeparator) {
                HorizontalDivider(
                    modifier = Modifier.padding(start = 16.dp),
                    thickness = 0.5.dp,
                    color = separator,
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 44.dp)
                    .padding(
                        horizontal = if (group != null) 16.dp else SettingsItemsPaddings.Horizontal,
                        vertical = 8.dp,
                    ),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                leading?.invoke()
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = label,
                        style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurface.copy(alpha = if (enabled) 1f else DISABLED_ALPHA),
                    )
                    if (subtitle != null) {
                        Text(
                            text = subtitle,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Row(
                    modifier = Modifier.defaultMinSize(minWidth = 24.dp, minHeight = 24.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) { trailing() }
            }
            if (group == null) {
                HorizontalDivider(
                    modifier = Modifier.padding(start = SettingsItemsPaddings.Horizontal),
                    thickness = 0.5.dp,
                    color = separator,
                )
            }
        }
    }
}
