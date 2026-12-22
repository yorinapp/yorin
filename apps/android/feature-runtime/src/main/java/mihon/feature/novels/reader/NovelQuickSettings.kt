package mihon.feature.novels.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.components.GlassTheme
import mihon.feature.novels.NovelReaderSettings
import mihon.feature.novels.NovelReaderTheme
import mihon.feature.novels.NovelSetting
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Check
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.components.YorinSheet
import yorin.designsystem.components.YorinSlider

private val SheetBackground = Color(0xFF1C1C20)
private val Secondary = Color.White.copy(alpha = 0.72f)

/** The Aa sheet of the boards: Reading (mode, text size, theme, keep screen on), Text and Colours. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
internal fun NovelQuickSettings(
    model: NovelReaderModel,
    initialTab: Int,
    onAllSettings: () -> Unit,
    onDismiss: () -> Unit,
) {
    var tab by remember { mutableIntStateOf(initialTab) }
    val settings = model.settings
    val change = { key: String, value: Any -> model.settingsChanged(model.settings.with(key, value)) }
    GlassTheme {
        YorinSheet(
            onDismissRequest = onDismiss,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
            containerColor = SheetBackground,
            shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp),
            dragHandle = {
                Box(
                    Modifier.padding(top = 12.dp, bottom = 4.dp).size(width = 32.dp, height = 4.dp)
                        .clip(RoundedCornerShape(2.dp)).background(Color.White.copy(alpha = 0.4f)),
                )
            },
            contentWindowInsets = { BottomSheetDefaults.windowInsets },
        ) {
            Column(
                modifier = Modifier.padding(
                    horizontal = 20.dp,
                ).padding(bottom = 30.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Tabs(tab) { tab = it }
                when (tab) {
                    0 -> ReadingTab(model, settings, change, onAllSettings)
                    1 -> TextTab(settings, change)
                    else -> ColoursTab(settings, change)
                }
            }
        }
    }
}

@Composable
private fun Tabs(selected: Int, onSelect: (Int) -> Unit) {
    val labels = listOf(
        stringResource(MR.strings.novels_qs_tab_reading),
        stringResource(MR.strings.novels_qs_tab_text),
        stringResource(MR.strings.novels_qs_tab_colours),
    )
    Row(Modifier.fillMaxWidth()) {
        labels.forEachIndexed { index, label ->
            val on = index == selected
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(44.dp)
                    .selectable(on, role = Role.Tab, onClick = { onSelect(index) }),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    label,
                    color = if (on) NovelAccent else Secondary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                )
                Box(
                    Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(if (on) 3.dp else 1.dp)
                        .background(if (on) NovelAccent else Color.White.copy(alpha = 0.12f)),
                )
            }
        }
    }
}

@Composable
private fun Label(text: String) = Text(
    text.uppercase(),
    color = Secondary,
    fontSize = 12.sp,
    fontWeight = FontWeight.Bold,
    letterSpacing = 0.6.sp,
)

@Composable
private fun Chip(label: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .height(40.dp)
            .clip(RoundedCornerShape(20.dp))
            .then(
                if (selected) {
                    Modifier.background(NovelAccent.copy(alpha = 0.33f))
                } else {
                    Modifier.border(1.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(20.dp))
                },
            )
            .selectable(selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (selected) Icon(MaterialSymbols.Rounded.Check, null, Modifier.size(16.dp), tint = Color.White)
        Text(label, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Medium)
    }
}

@Composable
private fun ReadingTab(
    model: NovelReaderModel,
    settings: NovelReaderSettings,
    change: (String, Any) -> Unit,
    onAllSettings: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(stringResource(MR.strings.novels_qs_mode_label))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val mode = model.readingMode
            Chip(stringResource(MR.strings.novels_layout_paged), mode == NovelReaderModel.ReadingMode.PAGED) {
                model.setReadingMode(NovelReaderModel.ReadingMode.PAGED)
            }
            Chip(stringResource(MR.strings.novels_layout_scroll), mode == NovelReaderModel.ReadingMode.SCROLL) {
                model.setReadingMode(NovelReaderModel.ReadingMode.SCROLL)
            }
            Chip(
                stringResource(MR.strings.novels_layout_continuous),
                mode == NovelReaderModel.ReadingMode.CONTINUOUS,
            ) { model.setReadingMode(NovelReaderModel.ReadingMode.CONTINUOUS) }
        }
        Text(stringResource(MR.strings.novels_layout_continuous_hint), color = Secondary, fontSize = 13.sp)
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(stringResource(MR.strings.novels_qs_text_size))
        val sizes = NovelReaderSettings.spec("fontSize") as NovelSetting.Range
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SizeButton("A", 14.sp, stringResource(MR.strings.novels_qs_smaller), settings.fontSize > sizes.min) {
                change("fontSize", settings.fontSize - 1)
            }
            AccentSlider(
                value = settings.fontSize.toFloat(),
                range = sizes.min.toFloat()..sizes.max.toFloat(),
                modifier = Modifier.weight(1f),
                description = stringResource(MR.strings.novels_font_size),
            ) { change("fontSize", it.toInt()) }
            SizeButton("A", 21.sp, stringResource(MR.strings.novels_qs_larger), settings.fontSize < sizes.max) {
                change("fontSize", settings.fontSize + 1)
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(stringResource(MR.strings.novels_qs_theme))
        Themes(settings, change)
    }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(stringResource(MR.strings.novels_keep_screen_on), fontSize = 16.sp)
        Switch(
            checked = settings.keepAwake,
            onCheckedChange = { change("keepAwake", it) },
            colors = SwitchDefaults.colors(
                checkedTrackColor = NovelAccent,
                checkedThumbColor = Color.White,
                checkedBorderColor = NovelAccent,
            ),
        )
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(48.dp)
            .clip(RoundedCornerShape(24.dp))
            .background(Color.White.copy(alpha = 0.1f))
            .selectable(false, role = Role.Button, onClick = onAllSettings),
        contentAlignment = Alignment.Center,
    ) { Text(stringResource(MR.strings.novels_qs_all_settings), fontSize = 15.sp, fontWeight = FontWeight.Medium) }
}

@Composable
private fun TextTab(settings: NovelReaderSettings, change: (String, Any) -> Unit) {
    val font = settings.string("font")
    val imported = settings.string("customFontName")
    val fonts = buildList {
        add("newsreader" to "Newsreader")
        add("atkinson" to "Atkinson Hyperlegible")
        add("system-serif" to stringResource(MR.strings.novels_font_system_serif))
        add("system-sans" to stringResource(MR.strings.novels_font_system_sans))
        if (imported.isNotEmpty()) add("custom" to imported)
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(stringResource(MR.strings.novels_rs_font))
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            fonts.forEach { (id, label) -> Chip(label, font == id) { change("font", id) } }
        }
    }
    SliderBlock(stringResource(MR.strings.novels_line_spacing), settings, "lineSpacing", change)
    SliderBlock(stringResource(MR.strings.novels_rs_margin_h), settings, "marginH", change)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(stringResource(MR.strings.novels_rs_align))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(
                "auto" to stringResource(MR.strings.novels_rs_align_auto),
                "start" to stringResource(MR.strings.novels_rs_align_start),
                "justify" to stringResource(MR.strings.novels_rs_align_justify),
            ).forEach { (id, label) -> Chip(label, settings.string("align") == id) { change("align", id) } }
        }
    }
}

@Composable
private fun ColoursTab(settings: NovelReaderSettings, change: (String, Any) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Label(stringResource(MR.strings.novels_qs_theme))
        Themes(settings, change)
    }
    SliderBlock(stringResource(MR.strings.novels_rs_dim), settings, "dim", change)
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(stringResource(MR.strings.novels_follow_system), fontSize = 16.sp)
        Switch(
            checked = settings.bool("followSystem"),
            onCheckedChange = { change("followSystem", it) },
            colors = SwitchDefaults.colors(
                checkedTrackColor = NovelAccent,
                checkedThumbColor = Color.White,
                checkedBorderColor = NovelAccent,
            ),
        )
    }
}

@Composable
private fun SliderBlock(title: String, settings: NovelReaderSettings, key: String, change: (String, Any) -> Unit) {
    val spec = NovelReaderSettings.spec(key) as NovelSetting.Range
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Label(title)
        AccentSlider(
            value = settings.double(key).toFloat(),
            range = spec.min.toFloat()..spec.max.toFloat(),
            modifier = Modifier.fillMaxWidth(),
            description = title,
        ) {
            val step = spec.step
            change(key, if (spec.integral || step == null) it.toInt() else Math.round(it / step) * step)
        }
    }
}

/** The slider of the boards: a thick accent track; the value is written when the thumb is released. */
@Composable
private fun AccentSlider(
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    modifier: Modifier,
    description: String,
    onChange: (Float) -> Unit,
) {
    var dragged by remember { mutableFloatStateOf(value) }
    var dragging by remember { mutableStateOf(false) }
    YorinSlider(
        value = if (dragging) dragged else value,
        onValueChange = {
            dragging = true
            dragged = it
        },
        onValueChangeFinished = {
            dragging = false
            onChange(dragged)
        },
        valueRange = range,
        colors = SliderDefaults.colors(
            thumbColor = NovelAccent,
            activeTrackColor = NovelAccent,
            inactiveTrackColor = Color.White.copy(alpha = 0.12f),
        ),
        modifier = modifier.semantics { contentDescription = description },
    )
}

@Composable
private fun SizeButton(
    letter: String,
    size: androidx.compose.ui.unit.TextUnit,
    description: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(48.dp)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = if (enabled) 0.1f else 0.05f))
            .selectable(false, enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = description },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            letter,
            fontFamily = FontFamily.Serif,
            fontSize = size,
            fontWeight = FontWeight.SemiBold,
            color = Color.White.copy(alpha = if (enabled) 1f else 0.35f),
        )
    }
}

@Composable
private fun Themes(settings: NovelReaderSettings, change: (String, Any) -> Unit) {
    val current = settings.string("theme")
    val labels = mapOf(
        NovelReaderTheme.PAPER to stringResource(MR.strings.novels_theme_paper),
        NovelReaderTheme.SEPIA to stringResource(MR.strings.novels_theme_sepia),
        NovelReaderTheme.NIGHT to stringResource(MR.strings.novels_theme_night),
        NovelReaderTheme.BLACK to stringResource(MR.strings.novels_theme_black),
        NovelReaderTheme.CUSTOM to stringResource(MR.strings.novels_qs_custom_colours),
    )
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        NovelReaderTheme.entries.forEach { theme ->
            val custom = theme == NovelReaderTheme.CUSTOM
            val on = current == theme.id
            val fill = when {
                custom && on -> Color(parseHex(settings.string("customBg")))
                custom -> Color.White.copy(alpha = 0.1f)
                else -> Color(theme.background)
            }
            Box(
                modifier = Modifier
                    .size(52.dp)
                    .clip(CircleShape)
                    .background(fill)
                    .border(
                        2.dp,
                        if (on) NovelAccent else Color.White.copy(alpha = 0.18f),
                        CircleShape,
                    )
                    .selectable(on, role = Role.RadioButton, onClick = { change("theme", theme.id) })
                    .semantics { contentDescription = labels.getValue(theme) },
                contentAlignment = Alignment.Center,
            ) {
                if (custom && !on) {
                    Icon(MaterialSymbols.Rounded.Add, null, Modifier.size(18.dp), tint = Color.White)
                } else {
                    Text(
                        "Aa",
                        fontFamily = FontFamily.Serif,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (custom) Color(parseHex(settings.string("customFg"))) else Color(theme.text),
                    )
                }
            }
        }
    }
}

private fun parseHex(hex: String): Long =
    runCatching { 0xFF000000 or hex.removePrefix("#").toLong(16) }.getOrDefault(0xFFFBF8F1)
