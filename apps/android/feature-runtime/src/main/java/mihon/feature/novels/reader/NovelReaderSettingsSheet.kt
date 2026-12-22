package mihon.feature.novels.reader

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextIndent
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import mihon.feature.novels.NovelReaderSettings
import mihon.feature.novels.NovelReaderTheme
import mihon.feature.novels.NovelSetting
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Delete
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.designsystem.components.YorinSlider
import yorin.designsystem.components.YorinTextField
import yorin.designsystem.theme.LocalDeviceCapabilities

private enum class Section(val keys: List<String>) {
    TEXT(
        listOf(
            "font", "customFontName", "fontSize", "fontWeight", "lineSpacing", "paragraphSpacing", "paragraphIndent",
            "letterSpacing", "wordSpacing", "align", "hyphenate",
        ),
    ),
    PAGE(
        listOf(
            "marginH",
            "marginV",
            "maxWidth",
            "columns",
            "mode",
        ),
    ),
    TURNING(listOf("pageTurn", "pageTurnSpeed", "tapZones", "tapGrid", "invertTaps", "volumeKeys")),
    STATUS(
        listOf(
            "showHeader",
            "showFooter",
            "headerLeft",
            "headerCentre",
            "headerRight",
            "footerLeft",
            "footerCentre",
            "footerRight",
        ),
    ),
    COLOURS(
        listOf(
            "theme",
            "customBg",
            "customFg",
            "customLink",
            "dim",
            "followSystem",
            "dayTheme",
            "nightTheme",
        ),
    ),
    CONTENT(listOf("images", "publisherStyles", "chapterTitle", "dropCap", "smartQuotes")),
    READING(
        listOf(
            "status", "clock", "battery", "header", "keepAwake",
            "autoScroll", "autoPageSeconds", "ttsRate", "ttsVoice",
        ),
    ),
    PROFILES(emptyList()),
}

/** The `Aa` sheet: Text, Page, Colours, Content, Reading and Profiles, with a live preview line on top. */
@Composable
fun NovelReaderSettingsSheet(model: NovelReaderModel, onDismiss: () -> Unit) {
    val settings = model.settings
    var section by rememberSaveable { mutableIntStateOf(0) }
    val change = { key: String, value: Any -> model.settingsChanged(settings.with(key, value)) }
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(vertical = 16.dp)) {
            Text(
                text = stringResource(MR.strings.novels_reader_settings),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            Preview(settings, model)
            SectionTabs(section) { section = it }
            val current = Section.entries[section]
            // A stable minimum height keeps the sheet from jumping when the tab changes.
            Column(Modifier.heightIn(min = 420.dp)) {
                when (current) {
                    Section.TEXT -> TextSection(settings, model, change)
                    Section.PAGE -> PageSection(settings, model, change)
                    Section.TURNING -> TurningSection(settings, change)
                    Section.STATUS -> StatusSection(settings, change)
                    Section.COLOURS -> ColourSection(settings, change)
                    Section.CONTENT -> ContentSection(settings, change)
                    Section.READING -> ReadingSection(settings, model, change)
                    Section.PROFILES -> ProfileSection(model)
                }
                if (current.keys.isNotEmpty()) {
                    GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
                        GroupedRow(
                            title = stringResource(MR.strings.novels_rs_reset_section),
                            chevron = false,
                            titleColor = MaterialTheme.colorScheme.error,
                            onClick = { model.settingsChanged(settings.apply(defaultsOf(current.keys))) },
                        )
                    }
                }
            }
        }
    }
}

private fun defaultsOf(keys: List<String>): JsonObject {
    val initial = NovelReaderSettings.INITIAL.toJson()
    return JsonObject(initial.filterKeys { it in keys })
}

@Composable
private fun sectionLabel(section: Section) = stringResource(
    when (section) {
        Section.TEXT -> MR.strings.novels_rs_section_text
        Section.PAGE -> MR.strings.novels_rs_section_page
        Section.TURNING -> MR.strings.novels_rs_section_turning
        Section.STATUS -> MR.strings.novels_rs_section_status
        Section.COLOURS -> MR.strings.novels_rs_section_colours
        Section.CONTENT -> MR.strings.novels_rs_section_content
        Section.READING -> MR.strings.novels_rs_section_reading
        Section.PROFILES -> MR.strings.novels_rs_section_profiles
    },
)

@Composable
private fun SectionTabs(selected: Int, onSelect: (Int) -> Unit) {
    Row(
        Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        val primary = MaterialTheme.colorScheme.primary
        Section.entries.forEachIndexed { index, section ->
            val on = index == selected
            val label = sectionLabel(section)
            val requester = remember { BringIntoViewRequester() }
            LaunchedEffect(on) { if (on) requester.bringIntoView() }
            Box(
                modifier = Modifier
                    .bringIntoViewRequester(requester)
                    .defaultMinSize(minHeight = 48.dp)
                    .clip(RoundedCornerShape(24.dp))
                    .background(if (on) primary else MaterialTheme.colorScheme.surfaceContainerHighest)
                    .clickable(role = Role.Tab) { onSelect(index) }
                    .semantics { this.selected = on }
                    .padding(horizontal = 16.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    label,
                    style = MaterialTheme.typography.labelLarge,
                    color = if (on) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface,
                )
            }
        }
    }
}

/** One sample line in the colours, font and spacing the settings give. */
@Composable
private fun Preview(settings: NovelReaderSettings, model: NovelReaderModel) {
    val colours = settings.colours(isSystemInDarkTheme())
    val size = settings.fontSize
    val family = remember(settings.string("font"), settings.string("customFontName")) {
        when (settings.string("font")) {
            "atkinson", "system-sans" -> FontFamily.SansSerif
            "custom" -> model.customFontFile()?.let { file ->
                runCatching { FontFamily(Font(file)) }.getOrNull()
            } ?: FontFamily.Serif
            else -> FontFamily.Serif
        }
    }
    val justified = settings.string("align") == "justify" || (settings.string("align") == "auto" && model.isBook)
    val dropCap = settings.string("dropCap") == "on" || (settings.string("dropCap") == "auto" && model.isBook)
    val body = stringResource(MR.strings.novels_rs_preview)
    val bodyStyle = TextStyle(
        fontFamily = family,
        fontSize = size.sp,
        fontWeight = FontWeight(settings.int("fontWeight")),
        lineHeight = (size * settings.double("lineSpacing")).sp,
        letterSpacing = settings.double("letterSpacing").em,
        textAlign = if (justified) TextAlign.Justify else TextAlign.Start,
        textIndent = TextIndent(firstLine = settings.double("paragraphIndent").em),
        color = Color(colours.text),
    )
    Box(
        modifier = Modifier
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Color(colours.background)),
    ) {
        Column(
            Modifier.padding(
                horizontal = (settings.double("marginH") / 4).dp.coerceAtMost(40.dp) + 12.dp,
                vertical = 12.dp,
            ),
        ) {
            if (settings.bool("chapterTitle")) {
                Text(
                    stringResource(MR.strings.novels_rs_preview_kicker).uppercase(),
                    style = bodyStyle.copy(
                        fontSize = (size * 0.6f).sp,
                        textAlign = TextAlign.Center,
                        letterSpacing = 0.15.em,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )
                Text(
                    stringResource(MR.strings.novels_rs_preview_title),
                    style = bodyStyle.copy(
                        fontSize = (size * 1.3f).sp,
                        textAlign = TextAlign.Center,
                        textIndent = TextIndent(),
                    ),
                    modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
                )
            }
            Text(
                text = if (dropCap) {
                    androidx.compose.ui.text.buildAnnotatedString {
                        withStyle(
                            androidx.compose.ui.text.SpanStyle(
                                fontSize = (size * 2.2f).sp,
                                fontWeight = FontWeight.Bold,
                            ),
                        ) {
                            append(body.take(1))
                        }
                        append(body.drop(1))
                    }
                } else {
                    androidx.compose.ui.text.AnnotatedString(body)
                },
                maxLines = 4,
                style = bodyStyle,
            )
        }
        val dim = settings.int("dim")
        if (dim > 0) Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = dim / 100f)))
    }
}

// ---- sections ---------------------------------------------------------------------------------------------

private typealias Change = (String, Any) -> Unit

@Composable
private fun TextSection(settings: NovelReaderSettings, model: NovelReaderModel, change: Change) {
    val context = LocalContext.current
    val hasFilePicker = LocalDeviceCapabilities.current.hasFilePicker
    val scope = rememberCoroutineScope()
    var importFailed by remember { mutableStateOf(false) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch { importFailed = !model.importFont(uri) }
    }
    val font = settings.string("font")
    val imported = settings.string("customFontName")
    val fonts = buildList {
        add("newsreader" to "Newsreader")
        add("atkinson" to "Atkinson Hyperlegible")
        add("system-serif" to stringResource(MR.strings.novels_font_system_serif))
        add("system-sans" to stringResource(MR.strings.novels_font_system_sans))
        if (imported.isNotEmpty()) add("custom" to imported)
    }
    GroupedSection(modifier = Modifier.padding(top = 8.dp), header = stringResource(MR.strings.novels_rs_font)) {
        fonts.forEachIndexed { index, (id, label) ->
            if (index > 0) GroupedDivider(startInset = 16.dp)
            GroupedRow(
                title = label,
                chevron = false,
                trailing = { if (id == font) Text("✓", color = MaterialTheme.colorScheme.primary) },
                onClick = { change("font", id) },
            )
        }
        GroupedDivider(startInset = 16.dp)
        GroupedRow(
            title = stringResource(MR.strings.novels_rs_font_import),
            subtitle = if (importFailed) {
                stringResource(MR.strings.novels_rs_font_import_failed)
            } else {
                stringResource(MR.strings.novels_rs_font_import_hint)
            },
            chevron = false,
            onClick = {
                try {
                    picker.launch(FONT_TYPES)
                } catch (_: ActivityNotFoundException) {
                    context.toast(
                        if (!hasFilePicker) MR.strings.tv_no_file_picker else MR.strings.file_picker_error,
                    )
                }
            },
        )
        if (imported.isNotEmpty()) {
            GroupedDivider(startInset = 16.dp)
            GroupedRow(
                title = stringResource(MR.strings.novels_rs_font_remove),
                chevron = false,
                titleColor = MaterialTheme.colorScheme.error,
                onClick = model::removeFont,
            )
        }
    }
    GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
        val sizes = NovelReaderSettings.spec("fontSize") as NovelSetting.Range
        StepperRow(
            title = stringResource(MR.strings.novels_font_size),
            value = "${settings.fontSize}",
            canDecrease = settings.fontSize > sizes.min,
            canIncrease = settings.fontSize < sizes.max,
            onDecrease = { change("fontSize", settings.fontSize - 1) },
            onIncrease = { change("fontSize", settings.fontSize + 1) },
        )
        GroupedDivider(startInset = 16.dp)
        StepperRow(
            title = stringResource(MR.strings.novels_rs_weight),
            value = "${settings.int("fontWeight")}",
            canDecrease = settings.int("fontWeight") > 300,
            canIncrease = settings.int("fontWeight") < 700,
            onDecrease = { change("fontWeight", settings.int("fontWeight") - 100) },
            onIncrease = { change("fontWeight", settings.int("fontWeight") + 100) },
        )
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_line_spacing, settings, "lineSpacing", change)
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_rs_paragraph_spacing, settings, "paragraphSpacing", change, suffix = " em")
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_rs_paragraph_indent, settings, "paragraphIndent", change, suffix = " em")
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_rs_letter_spacing, settings, "letterSpacing", change, suffix = " em")
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_rs_word_spacing, settings, "wordSpacing", change, suffix = " em")
    }
    GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
            Text(stringResource(MR.strings.novels_rs_align), Modifier.padding(bottom = 6.dp))
            SegmentedPicker(
                options = listOf(
                    stringResource(MR.strings.novels_rs_align_auto),
                    stringResource(MR.strings.novels_rs_align_start),
                    stringResource(MR.strings.novels_rs_align_justify),
                ),
                selectedIndex = listOf("auto", "start", "justify").indexOf(settings.string("align")).coerceAtLeast(0),
                onSelect = { change("align", listOf("auto", "start", "justify")[it]) },
            )
        }
        GroupedDivider(startInset = 16.dp)
        GroupedSwitchRow(
            title = stringResource(MR.strings.novels_rs_hyphenate),
            checked = settings.bool("hyphenate"),
            onCheckedChange = { change("hyphenate", it) },
        )
    }
}

private val FONT_TYPES = arrayOf(
    "font/ttf", "font/otf", "font/woff", "font/woff2", "application/x-font-ttf", "application/x-font-otf",
    "application/font-woff", "application/font-sfnt", "application/octet-stream",
)

@Composable
private fun PageSection(settings: NovelReaderSettings, model: NovelReaderModel, change: Change) {
    GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
        SliderRow(MR.strings.novels_rs_margin_h, settings, "marginH", change, suffix = " px")
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_rs_margin_v, settings, "marginV", change, suffix = " px")
        GroupedDivider(startInset = 16.dp)
        val maxWidth = settings.int("maxWidth")
        Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
            val none = stringResource(MR.strings.novels_rs_none)
            val label = if (maxWidth == 0) none else stringResource(MR.strings.novels_rs_max_width_value, maxWidth)
            SliderBody(
                title = stringResource(MR.strings.novels_rs_max_width),
                valueLabel = label,
                value = if (maxWidth == 0) 39f else maxWidth.toFloat(),
                range = 39f..120f,
                steps = 80,
                onChange = { change("maxWidth", if (it < 40f) 0 else it.toInt()) },
            )
        }
    }
    GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
        PickerRow(
            title = stringResource(MR.strings.novels_rs_columns),
            ids = NovelSetting.Columns.OPTIONS,
            labels = listOf("1", "2", stringResource(MR.strings.novels_rs_columns_auto)),
            selected = settings.string("columns"),
            enabled = settings.string("mode") == "paged",
        ) { change("columns", it) }
        GroupedDivider(startInset = 16.dp)
        PickerRow(
            title = stringResource(MR.strings.novels_layout),
            ids = NovelReaderModel.ReadingMode.entries.map { it.name },
            labels = listOf(
                stringResource(MR.strings.novels_layout_paged),
                stringResource(MR.strings.novels_layout_scroll),
                stringResource(MR.strings.novels_layout_continuous),
            ),
            selected = model.readingMode.name,
        ) { model.setReadingMode(NovelReaderModel.ReadingMode.valueOf(it)) }
    }
}

@Composable
private fun TurningSection(settings: NovelReaderSettings, change: Change) {
    GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
        PickerRow(
            title = stringResource(MR.strings.novels_rs_page_turn),
            ids = NovelReaderSettings.PAGE_TURNS,
            labels = listOf(
                stringResource(MR.strings.novels_rs_turn_none),
                stringResource(MR.strings.novels_rs_turn_slide),
                stringResource(MR.strings.novels_rs_turn_cover),
                stringResource(MR.strings.novels_rs_turn_fade),
                stringResource(MR.strings.novels_rs_turn_curl),
                stringResource(MR.strings.novels_rs_turn_scroll),
            ),
            selected = settings.string("pageTurn"),
        ) { change("pageTurn", it) }
        GroupedDivider(startInset = 16.dp)
        PickerRow(
            title = stringResource(MR.strings.novels_rs_turn_speed),
            ids = listOf("fast", "normal", "slow"),
            labels = listOf(
                stringResource(MR.strings.novels_rs_speed_fast),
                stringResource(MR.strings.novels_rs_speed_normal),
                stringResource(MR.strings.novels_rs_speed_slow),
            ),
            selected = settings.string("pageTurnSpeed"),
        ) { change("pageTurnSpeed", it) }
    }
    GroupedSection(
        modifier = Modifier.padding(top = 12.dp),
        footer = if (settings.string("tapZones") ==
            "grid"
        ) {
            stringResource(MR.strings.novels_rs_tap_grid_hint)
        } else {
            null
        },
    ) {
        PickerRow(
            title = stringResource(MR.strings.novels_rs_tap_zones),
            ids = listOf("edges", "sides", "bottom", "grid", "off"),
            labels = listOf(
                stringResource(MR.strings.novels_rs_tap_edges),
                stringResource(MR.strings.novels_rs_tap_sides),
                stringResource(MR.strings.novels_rs_tap_bottom),
                stringResource(MR.strings.novels_rs_tap_grid),
                stringResource(MR.strings.novels_rs_tap_off),
            ),
            selected = settings.string("tapZones"),
        ) { change("tapZones", it) }
        if (settings.string("tapZones") == "grid") {
            TapGridEditor(settings.string("tapGrid")) { change("tapGrid", it) }
        }
        GroupedDivider(startInset = 16.dp)
        SwitchRow(MR.strings.novels_rs_invert_taps, settings, "invertTaps", change)
        GroupedDivider(startInset = 16.dp)
        SwitchRow(MR.strings.novels_volume_keys, settings, "volumeKeys", change)
    }
}

/** Nine cells, row by row; a tap cycles a cell through the actions. */
@Composable
private fun TapGridEditor(grid: String, onChange: (String) -> Unit) {
    val cells = grid.split(',')
    val actions = NovelSetting.TapGrid.ACTIONS
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        (0 until 3).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                (0 until 3).forEach { column ->
                    val at = row * 3 + column
                    val action = cells.getOrElse(at) { "none" }
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp)
                            .clip(RoundedCornerShape(8.dp))
                            .background(MaterialTheme.colorScheme.surfaceContainerHighest)
                            .clickable {
                                val next = actions[(actions.indexOf(action) + 1) % actions.size]
                                onChange(cells.toMutableList().also { it[at] = next }.joinToString(","))
                            },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(tapLabel(action), style = MaterialTheme.typography.labelMedium)
                    }
                }
            }
        }
    }
}

@Composable
private fun tapLabel(action: String) = stringResource(
    when (action) {
        "prev" -> MR.strings.novels_tap_prev
        "next" -> MR.strings.novels_tap_next
        "menu" -> MR.strings.novels_tap_menu
        "bookmark" -> MR.strings.novels_tap_bookmark
        else -> MR.strings.novels_tap_none
    },
)

@Composable
private fun StatusSection(settings: NovelReaderSettings, change: Change) {
    val ids = NovelReaderSettings.STATUS_ITEMS
    val labels = ids.map { statusItemLabel(it) }
    StatusPreview(settings)
    GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
        SwitchRow(MR.strings.novels_rs_show_header, settings, "showHeader", change)
        GroupedDivider(startInset = 16.dp)
        SwitchRow(MR.strings.novels_rs_show_footer, settings, "showFooter", change)
    }
    listOf(
        listOf(
            "headerLeft" to MR.strings.novels_rs_slot_header_left,
            "headerCentre" to MR.strings.novels_rs_slot_header_centre,
            "headerRight" to MR.strings.novels_rs_slot_header_right,
        ),
        listOf(
            "footerLeft" to MR.strings.novels_rs_slot_footer_left,
            "footerCentre" to MR.strings.novels_rs_slot_footer_centre,
            "footerRight" to MR.strings.novels_rs_slot_footer_right,
        ),
    ).forEach { group ->
        GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
            group.forEachIndexed { i, (key, title) ->
                if (i > 0) GroupedDivider(startInset = 16.dp)
                PickerRow(stringResource(title), ids, labels, settings.string(key)) { change(key, it) }
            }
        }
    }
}

/** A small page with the header and footer slots, dimmed when a bar is off. */
@Composable
private fun StatusPreview(settings: NovelReaderSettings) {
    val colours = settings.colours(isSystemInDarkTheme())
    val ink = Color(colours.text)

    @Composable
    fun bar(on: Boolean, keys: List<String>) {
        Row(Modifier.fillMaxWidth().alpha(if (on) 0.8f else 0.25f), horizontalArrangement = Arrangement.SpaceBetween) {
            keys.forEach { key ->
                val item = settings.string(key)
                Text(
                    text = if (item == "none") "" else statusItemLabel(item),
                    color = ink,
                    style = MaterialTheme.typography.labelSmall,
                    maxLines = 1,
                )
            }
        }
    }
    Column(
        Modifier
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Color(colours.background))
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        bar(settings.bool("showHeader"), listOf("headerLeft", "headerCentre", "headerRight"))
        repeat(3) {
            Box(
                Modifier.fillMaxWidth(
                    if (it ==
                        2
                    ) {
                        0.6f
                    } else {
                        1f
                    },
                ).height(6.dp).background(ink.copy(alpha = 0.15f)),
            )
        }
        bar(settings.bool("showFooter"), listOf("footerLeft", "footerCentre", "footerRight"))
    }
}

@Composable
private fun statusItemLabel(id: String) = stringResource(
    when (id) {
        "chapterTitle" -> MR.strings.novels_rs_item_chapter_title
        "bookTitle" -> MR.strings.novels_rs_item_book_title
        "pageChapter" -> MR.strings.novels_rs_item_page_chapter
        "pageBook" -> MR.strings.novels_rs_item_page_book
        "percentBook" -> MR.strings.novels_rs_item_percent_book
        "percentChapter" -> MR.strings.novels_rs_item_percent_chapter
        "timeLeftChapter" -> MR.strings.novels_rs_item_left_chapter
        "timeLeftBook" -> MR.strings.novels_rs_item_left_book
        "clock" -> MR.strings.novels_rs_clock
        "battery" -> MR.strings.novels_rs_battery
        else -> MR.strings.novels_rs_none
    },
)

@Composable
private fun themeLabel(theme: NovelReaderTheme) = stringResource(
    when (theme) {
        NovelReaderTheme.PAPER -> MR.strings.novels_theme_paper
        NovelReaderTheme.SEPIA -> MR.strings.novels_theme_sepia
        NovelReaderTheme.NIGHT -> MR.strings.novels_theme_night
        NovelReaderTheme.BLACK -> MR.strings.novels_theme_black
        NovelReaderTheme.CUSTOM -> MR.strings.novels_rs_theme_custom
    },
)

@Composable
private fun ColourSection(settings: NovelReaderSettings, change: Change) {
    val follow = settings.followSystem
    val themeIds = NovelReaderTheme.entries.map { it.id }
    val themeLabels = NovelReaderTheme.entries.map { themeLabel(it) }
    GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            NovelReaderTheme.entries.forEach { theme ->
                ThemeSwatch(theme, settings, theme.id == settings.string("theme"), Modifier.weight(1f)) {
                    change("theme", theme.id)
                }
            }
        }
        GroupedDivider(startInset = 16.dp)
        GroupedSwitchRow(
            title = stringResource(MR.strings.novels_follow_system),
            checked = follow,
            onCheckedChange = { change("followSystem", it) },
        )
        if (follow) {
            GroupedDivider(startInset = 16.dp)
            PickerRow(
                stringResource(MR.strings.novels_rs_day_theme),
                themeIds,
                themeLabels,
                settings.string("dayTheme"),
            ) {
                change("dayTheme", it)
            }
            GroupedDivider(startInset = 16.dp)
            PickerRow(
                stringResource(MR.strings.novels_rs_night_theme),
                themeIds,
                themeLabels,
                settings.string("nightTheme"),
            ) { change("nightTheme", it) }
        }
    }
    val usesCustom = settings.string("theme") == "custom" ||
        (follow && (settings.string("dayTheme") == "custom" || settings.string("nightTheme") == "custom"))
    val bg = settings.string("customBg")
    val warn = usesCustom && (
        NovelReaderSettings.lowContrast(settings.string("customFg"), bg) ||
            NovelReaderSettings.lowContrast(settings.string("customLink"), bg)
        )
    GroupedSection(
        modifier = Modifier.padding(top = 12.dp),
        header = stringResource(MR.strings.novels_rs_theme_custom),
        footer = if (warn) stringResource(MR.strings.novels_rs_contrast_warning) else null,
    ) {
        ColourRow(stringResource(MR.strings.novels_rs_custom_bg), bg) { change("customBg", it) }
        GroupedDivider(startInset = 16.dp)
        ColourRow(stringResource(MR.strings.novels_rs_custom_fg), settings.string("customFg")) {
            change("customFg", it)
        }
        GroupedDivider(startInset = 16.dp)
        ColourRow(stringResource(MR.strings.novels_rs_custom_link), settings.string("customLink")) {
            change("customLink", it)
        }
    }
    GroupedSection(modifier = Modifier.padding(top = 12.dp)) {
        SliderRow(MR.strings.novels_rs_dim, settings, "dim", change, suffix = " %")
    }
}

@Composable
private fun ContentSection(settings: NovelReaderSettings, change: Change) {
    GroupedSection(
        modifier = Modifier.padding(top = 8.dp),
        footer = stringResource(MR.strings.novels_rs_publisher_footer),
    ) {
        PickerRow(
            title = stringResource(MR.strings.novels_rs_images),
            ids = listOf("show", "hide"),
            labels = listOf(
                stringResource(MR.strings.novels_rs_images_show),
                stringResource(MR.strings.novels_rs_images_hide),
            ),
            selected = settings.string("images"),
        ) { change("images", it) }
        GroupedDivider(startInset = 16.dp)
        GroupedSwitchRow(
            title = stringResource(MR.strings.novels_rs_publisher_styles),
            checked = settings.string("publisherStyles") == "on",
            onCheckedChange = { change("publisherStyles", if (it) "on" else "off") },
        )
        GroupedDivider(startInset = 16.dp)
        GroupedSwitchRow(
            title = stringResource(MR.strings.novels_rs_chapter_title),
            checked = settings.bool("chapterTitle"),
            onCheckedChange = { change("chapterTitle", it) },
        )
    }
    GroupedSection(
        modifier = Modifier.padding(top = 12.dp),
        footer = stringResource(MR.strings.novels_rs_typography_footer),
    ) {
        val autoOnOff = listOf("auto", "on", "off")
        val labels = listOf(
            stringResource(MR.strings.novels_rs_auto_books),
            stringResource(MR.strings.novels_rs_on),
            stringResource(MR.strings.novels_rs_off),
        )
        PickerRow(stringResource(MR.strings.novels_rs_drop_cap), autoOnOff, labels, settings.string("dropCap")) {
            change("dropCap", it)
        }
        GroupedDivider(startInset = 16.dp)
        PickerRow(
            stringResource(MR.strings.novels_rs_smart_quotes),
            autoOnOff,
            labels,
            settings.string("smartQuotes"),
        ) {
            change("smartQuotes", it)
        }
    }
}

@Composable
private fun ReadingSection(settings: NovelReaderSettings, model: NovelReaderModel, change: Change) {
    var voiceDialog by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { model.loadVoices() }
    GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
        SwitchRow(MR.strings.novels_keep_screen_on, settings, "keepAwake", change)
    }
    GroupedSection(
        modifier = Modifier.padding(top = 12.dp),
        footer = stringResource(MR.strings.novels_rs_auto_footer),
    ) {
        SliderRow(MR.strings.novels_rs_auto_speed, settings, "autoScroll", change, zeroLabel = true)
        GroupedDivider(startInset = 16.dp)
        SliderRow(MR.strings.novels_rs_auto_page, settings, "autoPageSeconds", change, suffix = " s")
    }
    GroupedSection(modifier = Modifier.padding(top = 12.dp), header = stringResource(MR.strings.novels_rs_read_aloud)) {
        SliderRow(MR.strings.novels_rs_tts_rate, settings, "ttsRate", change, suffix = "×")
        GroupedDivider(startInset = 16.dp)
        val current = model.voices.firstOrNull { it.first == settings.ttsVoice }?.second
            ?: settings.ttsVoice.takeIf { it.isNotEmpty() }
            ?: stringResource(MR.strings.novels_rs_tts_voice_default)
        GroupedRow(
            title = stringResource(MR.strings.novels_rs_tts_voice),
            value = current,
            onClick = { voiceDialog = true },
        )
    }
    if (voiceDialog) {
        val default = stringResource(MR.strings.novels_rs_tts_voice_default)
        AlertDialog(
            onDismissRequest = { voiceDialog = false },
            modifier = Modifier.tvFocusOnEnter(),
            title = { Text(stringResource(MR.strings.novels_rs_tts_voice_pick)) },
            text = {
                LazyColumn {
                    items(listOf("" to default) + model.voices) { (id, label) ->
                        GroupedRow(
                            title = label,
                            chevron = false,
                            trailing = {
                                if (id ==
                                    settings.ttsVoice
                                ) {
                                    Text("✓", color = MaterialTheme.colorScheme.primary)
                                }
                            },
                            onClick = {
                                change("ttsVoice", id)
                                voiceDialog = false
                            },
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { voiceDialog = false }) { Text(stringResource(MR.strings.action_close)) }
            },
        )
    }
}

@Composable
private fun ProfileSection(model: NovelReaderModel) {
    var naming by remember { mutableStateOf(false) }
    val full = model.profiles.size >= NovelReaderSettings.MAX_PROFILES
    GroupedSection(
        modifier = Modifier.padding(top = 8.dp),
        footer = stringResource(if (full) MR.strings.novels_rs_profile_limit else MR.strings.novels_rs_profile_footer),
    ) {
        model.profiles.forEach { profile ->
            val apply = stringResource(MR.strings.novels_rs_profile_apply, profile.name)
            val delete = stringResource(MR.strings.novels_rs_profile_delete, profile.name)
            // Delete beside the row, not inside it: the D-pad cannot move into a focused row's own buttons.
            Row(verticalAlignment = Alignment.CenterVertically) {
                GroupedRow(
                    title = profile.name,
                    chevron = false,
                    modifier = Modifier.weight(1f).semantics { contentDescription = apply },
                    onClick = { model.applyProfile(profile) },
                )
                IconButton(
                    onClick = { model.deleteProfile(profile) },
                    modifier = Modifier.padding(end = 16.dp).size(48.dp),
                ) {
                    Icon(MaterialSymbols.Rounded.Delete, delete, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            GroupedDivider(startInset = 16.dp)
        }
        GroupedRow(
            title = stringResource(MR.strings.novels_rs_profile_save),
            chevron = false,
            titleColor = MaterialTheme.colorScheme.primary,
            onClick = { naming = true },
        )
    }
    GroupedSection(
        modifier = Modifier.padding(top = 12.dp),
        footer = stringResource(MR.strings.novels_this_title_footer),
    ) {
        GroupedSwitchRow(
            title = stringResource(MR.strings.novels_this_title_only),
            checked = model.perTitle,
            onCheckedChange = model::usePerTitle,
        )
    }
    if (naming) {
        var name by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { naming = false },
            modifier = Modifier.tvFocusOnEnter(),
            title = { Text(stringResource(MR.strings.novels_rs_profile_save)) },
            text = {
                YorinTextField(
                    value = name,
                    onValueChange = { name = it.take(NovelReaderSettings.MAX_PROFILE_NAME) },
                    label = stringResource(MR.strings.novels_rs_profile_name),
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(
                    enabled = name.isNotBlank(),
                    onClick = {
                        model.saveProfile(name)
                        naming = false
                    },
                ) { Text(stringResource(MR.strings.action_save)) }
            },
            dismissButton = {
                TextButton(onClick = { naming = false }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}

// ---- rows -------------------------------------------------------------------------------------------------

@Composable
private fun SwitchRow(
    title: dev.icerock.moko.resources.StringResource,
    settings: NovelReaderSettings,
    key: String,
    change: Change,
) = GroupedSwitchRow(
    title = stringResource(title),
    checked = settings.bool(key),
    onCheckedChange = { change(key, it) },
)

/** A slider over the contract range of [key], showing its value. */
@Composable
private fun SliderRow(
    title: dev.icerock.moko.resources.StringResource,
    settings: NovelReaderSettings,
    key: String,
    change: Change,
    suffix: String = "",
    zeroLabel: Boolean = false,
) {
    val range = NovelReaderSettings.spec(key) as NovelSetting.Range
    val value = settings.double(key)
    val text = when {
        zeroLabel && value == 0.0 -> stringResource(MR.strings.novels_rs_value_off)
        range.integral -> "${value.toInt()}$suffix"
        else -> "${"%.2f".format(value).trimEnd('0').trimEnd('.')}$suffix"
    }
    val steps = range.step?.let { ((range.max - range.min) / it).toInt() - 1 } ?: ((range.max - range.min).toInt() - 1)
    Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
        SliderBody(
            title = stringResource(title),
            valueLabel = text,
            value = value.toFloat(),
            range = range.min.toFloat()..range.max.toFloat(),
            steps = steps.coerceAtLeast(0),
            onChange = { change(key, if (range.integral) it.toInt() else it.toDouble()) },
        )
    }
}

@Composable
private fun SliderBody(
    title: String,
    valueLabel: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    steps: Int,
    onChange: (Float) -> Unit,
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        Text(valueLabel, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    YorinSlider(
        value = value,
        onValueChange = onChange,
        valueRange = range,
        steps = steps,
        colors = SliderDefaults.colors(activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent),
        modifier = Modifier.height(48.dp).semantics {
            contentDescription = title
            stateDescription = valueLabel
        },
    )
}

@Composable
private fun StepperRow(
    title: String,
    value: String,
    canDecrease: Boolean,
    canIncrease: Boolean,
    onDecrease: () -> Unit,
    onIncrease: () -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        StepButton("−", stringResource(MR.strings.novels_rs_decrease, title), canDecrease, onDecrease)
        Text(value, modifier = Modifier.widthIn(min = 40.dp), style = MaterialTheme.typography.titleMedium)
        StepButton("+", stringResource(MR.strings.novels_rs_increase, title), canIncrease, onIncrease)
    }
}

@Composable
private fun StepButton(label: String, description: String, enabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = enabled, modifier = Modifier.size(48.dp)) {
        Text(
            text = label,
            style = MaterialTheme.typography.titleLarge,
            modifier = Modifier.semantics { contentDescription = description },
        )
    }
}

/** A title over a segmented control; [ids] and [labels] line up. */
@Composable
private fun PickerRow(
    title: String,
    ids: List<String>,
    labels: List<String>,
    selected: String,
    enabled: Boolean = true,
    onSelect: (String) -> Unit,
) {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
        Text(
            title,
            Modifier.padding(bottom = 6.dp),
            color = if (enabled) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
        )
        SegmentedPicker(
            options = labels,
            selectedIndex = ids.indexOf(selected).coerceAtLeast(0),
            onSelect = { if (enabled) onSelect(ids[it]) },
        )
    }
}

@Composable
private fun ThemeSwatch(
    theme: NovelReaderTheme,
    settings: NovelReaderSettings,
    selected: Boolean,
    modifier: Modifier,
    onClick: () -> Unit,
) {
    val name = themeLabel(theme)
    val custom = theme == NovelReaderTheme.CUSTOM
    val background = if (custom) customBackground(settings) else theme.background
    val text = if (custom) {
        0xFF000000 or NovelReaderSettings.ensureContrast(settings.string("customFg"), settings.string("customBg"))
            .drop(1).toLong(16)
    } else {
        theme.text
    }
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.RadioButton, onClick = onClick)
            .semantics {
                contentDescription = name
                this.selected = selected
            },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            modifier = Modifier
                .size(48.dp)
                .clip(CircleShape)
                .background(Color(background))
                .border(
                    if (selected) 3.dp else 1.dp,
                    if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant,
                    CircleShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            Text("Aa", color = Color(text), style = MaterialTheme.typography.titleMedium)
        }
        Text(
            name,
            style = MaterialTheme.typography.labelSmall,
            maxLines = 1,
            modifier = Modifier.padding(top = 2.dp, bottom = 4.dp),
        )
    }
}

private fun customBackground(settings: NovelReaderSettings): Long =
    0xFF000000 or settings.string("customBg").drop(1).toLong(16)

/** A colour row: its swatch and hex, opening the picker. */
@Composable
private fun ColourRow(title: String, hex: String, onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    GroupedRow(
        title = title,
        value = hex,
        chevron = false,
        trailing = {
            Box(
                Modifier
                    .padding(start = 10.dp)
                    .size(28.dp)
                    .clip(CircleShape)
                    .background(Color(0xFF000000 or hex.drop(1).toLong(16)))
                    .border(1.dp, MaterialTheme.colorScheme.outlineVariant, CircleShape),
            )
        },
        onClick = { open = true },
    )
    if (open) ColourDialog(title, hex, onPick) { open = false }
}

@Composable
private fun ColourDialog(title: String, hex: String, onPick: (String) -> Unit, onDismiss: () -> Unit) {
    var rgb by remember {
        val n = hex.drop(1).toInt(16)
        mutableStateOf(
            floatArrayOf(((n shr 16) and 255).toFloat(), ((n shr 8) and 255).toFloat(), (n and 255).toFloat()),
        )
    }
    var text by remember { mutableStateOf(hex) }
    fun commit(values: FloatArray) {
        rgb = values
        val next = "#%02X%02X%02X".format(values[0].toInt(), values[1].toInt(), values[2].toInt())
        text = next
        onPick(next)
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.tvFocusOnEnter(),
        title = { Text(stringResource(MR.strings.novels_rs_pick_colour) + " · " + title) },
        text = {
            Column {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color(rgb[0] / 255f, rgb[1] / 255f, rgb[2] / 255f))
                        .border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(10.dp)),
                )
                listOf(
                    MR.strings.novels_rs_red,
                    MR.strings.novels_rs_green,
                    MR.strings.novels_rs_blue,
                ).forEachIndexed { channel, label ->
                    val name = stringResource(label)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(name, Modifier.widthIn(min = 56.dp), style = MaterialTheme.typography.bodyMedium)
                        YorinSlider(
                            value = rgb[channel],
                            onValueChange = { commit(rgb.copyOf().also { copy -> copy[channel] = it }) },
                            valueRange = 0f..255f,
                            modifier = Modifier.weight(1f).height(48.dp).semantics {
                                contentDescription = name
                                stateDescription = "${rgb[channel].toInt()}"
                            },
                        )
                    }
                }
                YorinTextField(
                    value = text,
                    onValueChange = { input ->
                        text = input.take(7)
                        NovelSetting.normalizeHex(text)?.let { valid ->
                            val n = valid.drop(1).toInt(16)
                            rgb = floatArrayOf(
                                ((n shr 16) and 255).toFloat(),
                                ((n shr 8) and 255).toFloat(),
                                (n and 255).toFloat(),
                            )
                            onPick(valid)
                        }
                    },
                    label = stringResource(MR.strings.novels_rs_hex),
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(
                        keyboardType = KeyboardType.Ascii,
                    ),
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                )
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_ok)) } },
    )
}
