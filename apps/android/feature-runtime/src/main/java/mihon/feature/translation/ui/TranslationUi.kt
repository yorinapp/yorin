package mihon.feature.translation.ui

import android.graphics.Typeface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.translation.TranslationPreferences
import mihon.feature.translation.manga.MangaLetteringPreview
import mihon.feature.translation.manga.MangaStyle
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.separator
import tachiyomi.presentation.core.util.collectAsState

/** A hairline between rows of a grouped card. */
@Composable
fun RowDivider() {
    HorizontalDivider(
        Modifier.padding(start = 16.dp),
        thickness = 0.5.dp,
        color = MaterialTheme.colorScheme.separator,
    )
}

/** Options side by side in one rounded track; the chosen one is lifted. */
@Composable
fun Segmented(
    options: List<Pair<String, String>>,
    selected: String,
    modifier: Modifier = Modifier,
    enabled: (String) -> Boolean = { true },
    onSelect: (String) -> Unit,
) {
    Row(
        modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(11.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .padding(2.dp),
    ) {
        options.forEach { (id, label) ->
            val on = id == selected
            val usable = enabled(id)
            Box(
                Modifier
                    .weight(1f)
                    .height(34.dp)
                    .clip(RoundedCornerShape(9.dp))
                    .background(if (on) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent)
                    .clickable(enabled = usable) { onSelect(id) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    label,
                    style = MaterialTheme.typography.labelLarge,
                    fontWeight = FontWeight.SemiBold,
                    color = when {
                        on -> MaterialTheme.colorScheme.onSecondaryContainer
                        usable -> MaterialTheme.colorScheme.onSurfaceVariant
                        else -> MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f)
                    },
                )
            }
        }
    }
}

/** A list of choices in a dialog; picking one closes it. */
@Composable
fun ChoiceDialog(
    title: String,
    options: List<Pair<String, String>>,
    selected: String,
    onPick: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            LazyColumn {
                items(options) { (id, label) ->
                    Row(
                        Modifier.fillMaxWidth().clickable {
                            onPick(id)
                            onDismiss()
                        },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(selected = id == selected, onClick = null)
                        Text(label, Modifier.padding(start = 12.dp, top = 12.dp, bottom = 12.dp))
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) } },
    )
}

@Composable
fun SwitchRow(title: String, checked: Boolean, subtitle: String? = null, onChange: (Boolean) -> Unit) {
    GroupedRow(
        title = title,
        subtitle = subtitle,
        chevron = false,
        trailing = { Switch(checked = checked, onCheckedChange = onChange) },
        onClick = { onChange(!checked) },
    )
}

/** The lettering a [TranslationPreferences] holds, as a [MangaStyle] for previews and the reader. */
fun lettering(prefs: TranslationPreferences, style: MangaStyle = MangaStyle()) = style.copy(
    font = prefs.mangaFont.get(),
    textCase = prefs.mangaTextCase.get(),
    colors = prefs.mangaColors.get(),
    size = prefs.mangaSize.get(),
)

@Composable
fun fontLabel(id: String) = when (id) {
    "clean" -> stringResource(MR.strings.translation_font_clean)
    "narrow" -> stringResource(MR.strings.translation_font_narrow)
    "serif" -> stringResource(MR.strings.translation_font_serif)
    else -> stringResource(MR.strings.translation_font_comic)
}

@Composable
fun sizeLabel(points: Int) = when (points) {
    14 -> stringResource(MR.strings.translation_size_small)
    18 -> stringResource(MR.strings.translation_size_medium)
    24 -> stringResource(MR.strings.translation_size_large)
    else -> stringResource(MR.strings.translation_size_original)
}

@Composable
fun capitalsLabel(case: String) = when (case) {
    "upper" -> stringResource(MR.strings.translation_capitals_always)
    "normal" -> stringResource(MR.strings.translation_capitals_never)
    else -> stringResource(MR.strings.translation_capitals_original)
}

@Composable
fun coloursLabel(colors: String) = when (colors) {
    "plain" -> stringResource(MR.strings.translation_colours_plain)
    else -> stringResource(MR.strings.translation_colours_page)
}

/** "Comic · like the original · page colours", for the Lettering row of the reader sheet. */
@Composable
fun letteringSummary(prefs: TranslationPreferences): String {
    val font by prefs.mangaFont.collectAsState()
    val size by prefs.mangaSize.collectAsState()
    val colors by prefs.mangaColors.collectAsState()
    return stringResource(
        MR.strings.translation_lettering_summary,
        fontLabel(font),
        sizeLabel(size).lowercase(),
        coloursLabel(colors).lowercase(),
    )
}

/** The sample balloon, original and lettered with the current settings. */
@Composable
fun LetteringPreview(prefs: TranslationPreferences, modifier: Modifier = Modifier) {
    val font by prefs.mangaFont.collectAsState()
    val case by prefs.mangaTextCase.collectAsState()
    val colors by prefs.mangaColors.collectAsState()
    val size by prefs.mangaSize.collectAsState()
    var images by remember {
        mutableStateOf<Pair<androidx.compose.ui.graphics.ImageBitmap, androidx.compose.ui.graphics.ImageBitmap>?>(null)
    }
    val sample = stringResource(MR.strings.translation_sample_translated)
    LaunchedEffect(font, case, colors, size, sample) {
        images = withContext(Dispatchers.Default) {
            val (before, after) = MangaLetteringPreview.render(
                MangaStyle(font = font, textCase = case, colors = colors, size = size),
                sample,
            )
            before.asImageBitmap() to after.asImageBitmap()
        }
    }
    Column(
        modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(MaterialTheme.colorScheme.surfaceVariant),
    ) {
        Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
            images?.let { (before, after) ->
                Image(
                    before,
                    null,
                    Modifier.weight(1f).clip(RoundedCornerShape(14.dp)),
                    contentScale = ContentScale.FillWidth,
                )
                Box(
                    Modifier.padding(
                        horizontal = 6.dp,
                    ).size(24.dp).clip(CircleShape).background(MaterialTheme.colorScheme.outlineVariant),
                    contentAlignment = Alignment.Center,
                ) { Icon(MaterialSymbols.Rounded.ChevronRight, null, Modifier.size(16.dp)) }
                Image(
                    after,
                    null,
                    Modifier.weight(1f).clip(RoundedCornerShape(14.dp)),
                    contentScale = ContentScale.FillWidth,
                )
            } ?: Box(Modifier.fillMaxWidth().height(120.dp))
        }
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(stringResource(MR.strings.translation_preview_original), style = MaterialTheme.typography.labelSmall)
            Text(stringResource(MR.strings.translation_preview_updates), style = MaterialTheme.typography.labelSmall)
        }
    }
}

private fun tileFamily(id: String): FontFamily = when (id) {
    "clean" -> FontFamily(Typeface.create("sans-serif", Typeface.BOLD))
    "narrow" -> FontFamily(Typeface.create("sans-serif-condensed", Typeface.BOLD))
    "serif" -> FontFamily(Typeface.create("serif", Typeface.BOLD))
    else -> FontFamily(Typeface.create("sans-serif-medium", Typeface.NORMAL))
}

/** The font, size, capitals and colours choices: what the translation looks like. */
@Composable
fun LetteringOptions(prefs: TranslationPreferences) {
    val font by prefs.mangaFont.collectAsState()
    val size by prefs.mangaSize.collectAsState()
    val case by prefs.mangaTextCase.collectAsState()
    val colors by prefs.mangaColors.collectAsState()
    var dialog by remember { mutableStateOf<String?>(null) }
    GroupedSection(header = stringResource(MR.strings.translation_lettering)) {
        Row(Modifier.fillMaxWidth().padding(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("", "clean", "narrow", "serif").forEach { id ->
                val on = font == id
                Column(
                    Modifier
                        .weight(1f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant)
                        .then(
                            if (on) {
                                Modifier.border(
                                    BorderStroke(2.dp, MaterialTheme.colorScheme.primary),
                                    RoundedCornerShape(14.dp),
                                )
                            } else {
                                Modifier
                            },
                        )
                        .clickable { prefs.mangaFont.set(id) }
                        .padding(vertical = 12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text("Aa", fontFamily = tileFamily(id), fontSize = 20.sp)
                    Text(
                        fontLabel(id),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
    GroupedSection(Modifier.padding(top = 16.dp)) {
        GroupedRow(
            title = stringResource(MR.strings.translation_size),
            value = sizeLabel(size),
            onClick = { dialog = "size" },
        )
        RowDivider()
        GroupedRow(
            title = stringResource(MR.strings.translation_capitals),
            value = capitalsLabel(case),
            onClick = { dialog = "case" },
        )
        RowDivider()
        GroupedRow(
            title = stringResource(MR.strings.translation_colours),
            subtitle = stringResource(MR.strings.translation_colours_sub),
            value = coloursLabel(colors),
            onClick = { dialog = "colors" },
        )
    }
    when (dialog) {
        "size" -> ChoiceDialog(
            stringResource(MR.strings.translation_size),
            listOf(0, 14, 18, 24).map { it.toString() to sizeLabel(it) },
            size.toString(),
            { prefs.mangaSize.set(it.toInt()) },
            { dialog = null },
        )
        "case" -> ChoiceDialog(
            stringResource(MR.strings.translation_capitals),
            listOf("auto", "upper", "normal").map { it to capitalsLabel(it) },
            case,
            { prefs.mangaTextCase.set(it) },
            { dialog = null },
        )
        "colors" -> ChoiceDialog(
            stringResource(MR.strings.translation_colours),
            listOf("page", "plain").map { it to coloursLabel(it) },
            colors,
            { prefs.mangaColors.set(it) },
            { dialog = null },
        )
    }
}
