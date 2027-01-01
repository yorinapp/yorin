package eu.kanade.presentation.reader.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.more.settings.widget.ListPreferenceWidget
import eu.kanade.presentation.reader.appbars.label
import eu.kanade.tachiyomi.ui.reader.setting.MinimalAction
import eu.kanade.tachiyomi.ui.reader.setting.MinimalActions
import eu.kanade.tachiyomi.ui.reader.setting.MinimalButtonsSide
import eu.kanade.tachiyomi.ui.reader.setting.MinimalSliderPlacement
import eu.kanade.tachiyomi.ui.reader.setting.MinimalSliderSide
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButton
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButtons
import eu.kanade.tachiyomi.ui.reader.setting.ReaderOrientation
import eu.kanade.tachiyomi.ui.reader.setting.ReaderPreferences
import eu.kanade.tachiyomi.ui.reader.setting.ReaderSettingsViewModel
import eu.kanade.tachiyomi.ui.reader.setting.ReaderShortcut
import eu.kanade.tachiyomi.ui.reader.setting.ReaderShortcuts
import eu.kanade.tachiyomi.ui.reader.setting.ReaderStyle
import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import mihon.icons.custommaterialsymbols.CustomMaterialSymbols
import mihon.icons.custommaterialsymbols.rounded.ScreenshotFrame
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.Crop
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.rounded.KeyboardArrowUp
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.Translate
import mihon.icons.materialsymbols.roundedfilled.CheckCircle
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.core.common.preference.Preference
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.CheckboxItem
import tachiyomi.presentation.core.components.HeadingItem
import tachiyomi.presentation.core.components.IosOptionGroup
import tachiyomi.presentation.core.components.IosOptionRow
import tachiyomi.presentation.core.components.SelectItem
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.designsystem.theme.LocalDeviceCapabilities

@Composable
internal fun ColumnScope.InterfacePage(viewModel: ReaderSettingsViewModel) {
    val prefs = viewModel.preferences
    val style by prefs.readerStyle.collectAsState()

    HeadingItem(MR.strings.reader_style)
    Row(
        modifier = Modifier.padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        StyleCard(
            modifier = Modifier.weight(1f),
            title = stringResource(MR.strings.reader_style_regular),
            summary = stringResource(MR.strings.reader_style_regular_summary),
            selected = style == ReaderStyle.REGULAR,
            minimal = false,
            onClick = { prefs.readerStyle.set(ReaderStyle.REGULAR) },
        )
        StyleCard(
            modifier = Modifier.weight(1f),
            title = stringResource(MR.strings.reader_style_minimal),
            summary = stringResource(MR.strings.reader_style_minimal_summary),
            selected = style == ReaderStyle.MINIMAL,
            minimal = true,
            onClick = { prefs.readerStyle.set(ReaderStyle.MINIMAL) },
        )
    }

    HeadingItem(MR.strings.reader_show_on_screen)
    IosOptionGroup {
        CheckboxItem(stringResource(MR.strings.reader_show_page_slider), prefs.showPageSlider)
        CheckboxItem(stringResource(MR.strings.reader_show_chapter_buttons), prefs.showChapterButtons)
        CheckboxItem(stringResource(MR.strings.reader_show_page_pill), prefs.showPagePill)
    }

    BarButtonsSettings(prefs)

    MinimalLayoutSettings(prefs)

    HeadingItem(MR.strings.reader_behaviour)
    IosOptionGroup {
        CheckboxItem(stringResource(MR.strings.reader_hide_controls_on_scroll), prefs.hideControlsOnScroll)
    }

    HeadingItem(MR.strings.reader_shortcuts_button)
    IosOptionGroup {
        ShortcutPicker(stringResource(MR.strings.reader_shortcut_long_press), prefs.shortcutLongPress)
        ShortcutPicker(stringResource(MR.strings.reader_shortcut_double_tap), prefs.shortcutDoubleTap)
        ShortcutPicker(stringResource(MR.strings.reader_shortcut_swipe_right), prefs.shortcutSwipeRight)
        ShortcutPicker(stringResource(MR.strings.reader_shortcut_swipe_left), prefs.shortcutSwipeLeft)
    }
}

@Composable
private fun MinimalLayoutSettings(prefs: ReaderPreferences) {
    val sideKey by prefs.minimalSliderSide.collectAsState()
    val placementKey by prefs.minimalSliderPlacement.collectAsState()
    val buttonIds by prefs.minimalButtons.collectAsState()
    val buttonsSideKey by prefs.minimalButtonsSide.collectAsState()
    val side = MinimalSliderSide.fromKey(sideKey)
    val placement = MinimalSliderPlacement.fromKey(placementKey)
    val caps = LocalDeviceCapabilities.current
    val buttons = MinimalActions.parse(buttonIds, caps.supportsOrientationLock, caps.supportsTouchGestures)
    var picking by remember { mutableStateOf(false) }

    HeadingItem(MR.strings.reader_minimal_layout)
    IosOptionGroup {
        InterfaceChoice(
            label = stringResource(MR.strings.reader_minimal_slider_side),
            value = side,
            options = MinimalSliderSide.entries,
            optionLabel = {
                stringResource(
                    when (it) {
                        MinimalSliderSide.LEFT -> MR.strings.reader_minimal_slider_left
                        MinimalSliderSide.RIGHT -> MR.strings.reader_minimal_slider_right
                        MinimalSliderSide.BOTTOM -> MR.strings.reader_minimal_slider_bottom
                    },
                )
            },
            onSelect = { prefs.minimalSliderSide.set(it.key) },
        )
        InterfaceChoice(
            label = stringResource(MR.strings.reader_minimal_buttons_side),
            value = MinimalButtonsSide.resolve(buttonsSideKey, side),
            options = MinimalButtonsSide.entries,
            optionLabel = {
                stringResource(
                    if (it == MinimalButtonsSide.LEFT) {
                        MR.strings.reader_minimal_slider_left
                    } else {
                        MR.strings.reader_minimal_slider_right
                    },
                )
            },
            onSelect = { prefs.minimalButtonsSide.set(it.key) },
        )
        if (side != MinimalSliderSide.BOTTOM) {
            InterfaceChoice(
                label = stringResource(MR.strings.reader_minimal_slider_height),
                value = placement,
                options = MinimalSliderPlacement.entries,
                optionLabel = {
                    stringResource(
                        when (it) {
                            MinimalSliderPlacement.LOW -> MR.strings.reader_minimal_slider_low
                            MinimalSliderPlacement.LOWER_MIDDLE -> MR.strings.reader_minimal_slider_lower_middle
                            MinimalSliderPlacement.MIDDLE -> MR.strings.reader_minimal_slider_middle
                            MinimalSliderPlacement.HIGH -> MR.strings.reader_minimal_slider_high
                        },
                    )
                },
                onSelect = { prefs.minimalSliderPlacement.set(it.key) },
            )
        }
        IosOptionRow(
            label = stringResource(MR.strings.reader_minimal_buttons),
            subtitle = buttons.map { it.label() }.joinToString(" · ")
                .ifEmpty { stringResource(MR.strings.reader_minimal_buttons_none) },
            onClick = { picking = true },
        )
    }
    if (picking) {
        MinimalButtonsDialog(
            selected = buttons,
            onChange = { prefs.minimalButtons.set(MinimalActions.serialize(it)) },
            onDismiss = { picking = false },
        )
    }
}

/** Pick up to [MinimalActions.MAX] buttons and put them in order; the hint shows once the limit is reached. */
@Composable
private fun MinimalButtonsDialog(
    selected: List<MinimalAction>,
    onChange: (List<MinimalAction>) -> Unit,
    onDismiss: () -> Unit,
) {
    val caps = LocalDeviceCapabilities.current
    val available = MinimalAction.entries.filter {
        it.available(caps.supportsOrientationLock, caps.supportsTouchGestures)
    }
    val full = selected.size >= MinimalActions.MAX
    AlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.tvFocusOnEnter(),
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_ok)) }
        },
        title = { Text(stringResource(MR.strings.reader_minimal_buttons)) },
        text = {
            Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                selected.forEachIndexed { index, action ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Row(
                            modifier = Modifier
                                .weight(1f)
                                .clickable { onChange(selected - action) }
                                .padding(vertical = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Checkbox(checked = true, onCheckedChange = null)
                            Text(action.label(), modifier = Modifier.padding(start = 12.dp))
                        }
                        IconButton(
                            enabled = index > 0,
                            onClick = { onChange(selected.swap(index, index - 1)) },
                        ) {
                            Icon(
                                MaterialSymbols.Rounded.KeyboardArrowUp,
                                stringResource(MR.strings.reader_minimal_button_move_up),
                            )
                        }
                        IconButton(
                            enabled = index < selected.lastIndex,
                            onClick = { onChange(selected.swap(index, index + 1)) },
                        ) {
                            Icon(
                                MaterialSymbols.Rounded.KeyboardArrowDown,
                                stringResource(MR.strings.reader_minimal_button_move_down),
                            )
                        }
                    }
                }
                available.filterNot { it in selected }.forEach { action ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable(enabled = !full) { onChange(selected + action) }
                            .padding(vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Checkbox(checked = false, onCheckedChange = null, enabled = !full)
                        Text(
                            action.label(),
                            modifier = Modifier.padding(start = 12.dp),
                            color = if (full) {
                                MaterialTheme.colorScheme.onSurface.copy(alpha = 0.4f)
                            } else {
                                Color.Unspecified
                            },
                        )
                    }
                }
                if (full) {
                    Text(
                        stringResource(MR.strings.reader_minimal_buttons_limit),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 8.dp),
                    )
                }
            }
        },
    )
}

/** The Regular bottom bar's buttons: which show and their order; Settings always stays. */
@Composable
private fun BarButtonsSettings(prefs: ReaderPreferences) {
    val stored by prefs.barButtons.collectAsState()
    val chosen = ReaderBarButtons.parse(stored)
    val change = { buttons: List<ReaderBarButton> -> prefs.barButtons.set(ReaderBarButtons.serialize(buttons)) }

    HeadingItem(MR.strings.reader_bar_buttons)
    IosOptionGroup {
        chosen.forEachIndexed { index, button ->
            IosOptionRow(
                label = button.label(),
                onClick = null,
                leading = { Icon(button.icon(), contentDescription = null, modifier = Modifier.size(24.dp)) },
                trailing = {
                    IconButton(
                        enabled = index > 0,
                        onClick = { change(chosen.swap(index, index - 1)) },
                        modifier = Modifier.size(40.dp),
                    ) {
                        Icon(
                            MaterialSymbols.Rounded.KeyboardArrowUp,
                            stringResource(MR.strings.reader_minimal_button_move_up),
                        )
                    }
                    IconButton(
                        enabled = index < chosen.lastIndex,
                        onClick = { change(chosen.swap(index, index + 1)) },
                        modifier = Modifier.size(40.dp),
                    ) {
                        Icon(
                            MaterialSymbols.Rounded.KeyboardArrowDown,
                            stringResource(MR.strings.reader_minimal_button_move_down),
                        )
                    }
                    IconButton(onClick = { change(chosen - button) }, modifier = Modifier.size(40.dp)) {
                        Icon(MaterialSymbols.Rounded.Close, stringResource(MR.strings.action_remove))
                    }
                },
            )
        }
        IosOptionRow(
            label = stringResource(MR.strings.action_settings),
            onClick = null,
            enabled = false,
            leading = {
                Icon(MaterialSymbols.Rounded.Settings, contentDescription = null, modifier = Modifier.size(24.dp))
            },
        )
    }
    val available = ReaderBarButton.entries.filter { it !in chosen }
    if (available.isNotEmpty()) {
        HeadingItem(MR.strings.reader_bar_buttons_add)
        IosOptionGroup {
            available.forEach { button ->
                IosOptionRow(
                    label = button.label(),
                    onClick = { change(chosen + button) },
                    leading = { Icon(button.icon(), contentDescription = null, modifier = Modifier.size(24.dp)) },
                    trailing = { Icon(MaterialSymbols.Rounded.Add, stringResource(MR.strings.action_add)) },
                )
            }
        }
    }
    Text(
        stringResource(MR.strings.reader_bar_buttons_summary),
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 24.dp, vertical = 8.dp),
    )
}

@Composable
private fun ReaderBarButton.label(): String = stringResource(
    when (this) {
        ReaderBarButton.READING_MODE -> MR.strings.viewer
        ReaderBarButton.TRANSLATE -> MR.strings.translation_manga_translate_page
        ReaderBarButton.ROTATION_LOCK -> MR.strings.rotation_type
        ReaderBarButton.CROP_BORDERS -> MR.strings.pref_crop_borders
        ReaderBarButton.AUTO_SCROLL -> MR.strings.auto_scroll
        ReaderBarButton.SCREENSHOT -> MR.strings.screenshot
    },
)

private fun ReaderBarButton.icon(): ImageVector = when (this) {
    ReaderBarButton.READING_MODE -> ReadingMode.LEFT_TO_RIGHT.icon
    ReaderBarButton.TRANSLATE -> MaterialSymbols.Rounded.Translate
    ReaderBarButton.ROTATION_LOCK -> ReaderOrientation.FREE.icon
    ReaderBarButton.CROP_BORDERS -> MaterialSymbols.Rounded.Crop
    ReaderBarButton.AUTO_SCROLL -> MaterialSymbols.RoundedFilled.PlayArrow
    ReaderBarButton.SCREENSHOT -> CustomMaterialSymbols.Rounded.ScreenshotFrame
}

private fun <T> List<T>.swap(a: Int, b: Int): List<T> = toMutableList().also {
    val item = it[a]
    it[a] = it[b]
    it[b] = item
}

@Composable
private fun ShortcutPicker(label: String, pref: Preference<ReaderShortcut>) {
    val value by pref.collectAsState()
    val options = ReaderShortcuts.choices(LocalDeviceCapabilities.current.isDpad)
    InterfaceChoice(
        label = label,
        value = if (value in options) value else ReaderShortcut.NONE,
        options = options,
        optionLabel = { it.label() },
        onSelect = pref::set,
    )
}

@Composable
private fun <T> InterfaceChoice(
    label: String,
    value: T,
    options: List<T>,
    optionLabel: @Composable (T) -> String,
    onSelect: (T) -> Unit,
) {
    if (LocalDeviceCapabilities.current.isDpad) {
        val entries = options.associateWith { optionLabel(it) }
        ListPreferenceWidget(
            value = value,
            title = label,
            subtitle = entries.getValue(value),
            icon = null,
            entries = entries,
            onValueChange = onSelect,
        )
    } else {
        SelectItem(
            label = label,
            options = options.map { optionLabel(it) }.toTypedArray(),
            selectedIndex = options.indexOf(value),
            onSelect = { onSelect(options[it]) },
        )
    }
}

@Composable
private fun StyleCard(
    title: String,
    summary: String,
    selected: Boolean,
    minimal: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(14.dp)
    Column(
        modifier = modifier
            .clip(shape)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .border(2.dp, if (selected) MaterialTheme.colorScheme.primary else Color.Transparent, shape)
            .clickable(onClick = onClick)
            .padding(10.dp),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(120.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(Color(0xFF2A3050)),
        ) {
            if (minimal) {
                Chip(Modifier.align(Alignment.TopStart).padding(8.dp).size(12.dp))
                Chip(
                    Modifier.align(
                        Alignment.TopStart,
                    ).padding(start = 24.dp, top = 8.dp, end = 8.dp).fillMaxWidth().height(12.dp),
                )
                Chip(Modifier.align(Alignment.TopEnd).padding(top = 26.dp, end = 8.dp).size(12.dp))
                Chip(
                    Modifier.align(
                        Alignment.BottomStart,
                    ).padding(start = 8.dp, bottom = 30.dp).size(width = 12.dp, height = 36.dp),
                )
                Chip(
                    Modifier.align(
                        Alignment.BottomStart,
                    ).padding(start = 8.dp, bottom = 8.dp).size(width = 12.dp, height = 18.dp),
                )
            } else {
                // The regular menu: a full-width top bar, then the slider and the button row along the bottom
                Chip(Modifier.align(Alignment.TopStart).fillMaxWidth().height(26.dp), RoundedCornerShape(0.dp))
                Dot(Modifier.align(Alignment.TopStart).padding(start = 8.dp, top = 9.dp))
                Dot(Modifier.align(Alignment.TopEnd).padding(end = 8.dp, top = 9.dp))
                Dot(Modifier.align(Alignment.TopEnd).padding(end = 22.dp, top = 9.dp))
                Chip(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(46.dp), RoundedCornerShape(0.dp))
                Box(
                    Modifier.align(Alignment.BottomStart).padding(start = 8.dp, end = 8.dp, bottom = 32.dp)
                        .fillMaxWidth().height(4.dp)
                        .background(Color.White.copy(alpha = 0.6f), RoundedCornerShape(50)),
                )
                Row(
                    modifier = Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(bottom = 8.dp),
                    horizontalArrangement = Arrangement.SpaceEvenly,
                ) {
                    repeat(5) { Dot(Modifier) }
                }
            }
        }
        Row(
            modifier = Modifier.padding(top = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            // On TV the selected card's border looks like the focus ring
            if (selected && LocalDeviceCapabilities.current.isDpad) {
                Icon(
                    imageVector = MaterialSymbols.RoundedFilled.CheckCircle,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(18.dp),
                )
            }
        }
        Text(summary, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Chip(modifier: Modifier, shape: Shape = RoundedCornerShape(50)) {
    Box(modifier = modifier.background(Color.Black.copy(alpha = 0.5f), shape))
}

@Composable
private fun Dot(modifier: Modifier) {
    Box(modifier = modifier.size(9.dp).background(Color.White.copy(alpha = 0.7f), RoundedCornerShape(50)))
}
