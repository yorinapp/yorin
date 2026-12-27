package mihon.feature.translation.manga

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import eu.kanade.tachiyomi.ui.reader.model.ReaderPage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.translation.TranslationChoices
import mihon.feature.translation.TranslationLanguageNames
import mihon.feature.translation.TranslationPreferences
import mihon.feature.translation.rememberTranslationChoices
import mihon.feature.translation.ui.LetteringOptions
import mihon.feature.translation.ui.Segmented
import mihon.feature.translation.ui.lettering
import mihon.feature.translation.ui.letteringSummary
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.SwapHoriz
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import yorin.core.translation.TranslationLanguages
import yorin.core.translation.TranslationReadingMode
import yorin.designsystem.components.YorinSheet
import java.util.Locale

/** The reader's Translate sheet: languages and engine, a Lettering row with its options, then This page / Whole chapter. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MangaTranslateDialog(
    controller: MangaTranslationController,
    prefs: TranslationPreferences,
    page: ReaderPage?,
    mode: TranslationReadingMode,
    onDismiss: () -> Unit,
) {
    val choices = rememberTranslationChoices()
    val state = controller.state
    var showLettering by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf<String?>(null) }
    val service = choices.service
    fun start(whole: Boolean) {
        choices.save()
        controller.enable(
            choices.config(),
            lettering(prefs, MangaStyle(mode = mode, locale = Locale.forLanguageTag(choices.to))),
            prefs.mangaBlur.get(),
            if (whole) page else null,
        )
        if (page != null) {
            if (whole) controller.translateChapter(page) else controller.retranslatePage(page)
        }
        onDismiss()
    }
    YorinSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                if (showLettering) {
                    IconCircle(MaterialSymbols.Rounded.Close, onClick = { showLettering = false })
                    Text(
                        stringResource(MR.strings.translation_lettering),
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.ExtraBold,
                        modifier = Modifier.weight(1f).padding(start = 12.dp),
                    )
                } else {
                    Text(
                        stringResource(MR.strings.translation_translate),
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.ExtraBold,
                        modifier = Modifier.weight(1f),
                    )
                    IconCircle(MaterialSymbols.Rounded.Close, onClick = onDismiss)
                }
            }
            if (showLettering) {
                mihon.feature.translation.ui.LetteringPreview(prefs)
                LetteringOptions(prefs)
            } else {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    LanguageCard(
                        stringResource(MR.strings.translation_from),
                        if (choices.from == TranslationLanguages.AUTO) {
                            stringResource(MR.strings.translation_detect)
                        } else {
                            TranslationLanguageNames.name(choices.from)
                        },
                        Modifier.weight(1f),
                    ) { picking = "from" }
                    IconCircle(MaterialSymbols.Rounded.SwapHoriz, enabled = choices.from != TranslationLanguages.AUTO) {
                        val from = choices.from
                        choices.from = choices.to
                        choices.to = from
                    }
                    LanguageCard(
                        stringResource(MR.strings.translation_to),
                        TranslationLanguageNames.name(choices.to),
                        Modifier.weight(1f),
                    ) { picking = "to" }
                }
                Segmented(
                    listOf(
                        "online" to stringResource(MR.strings.translation_online),
                        "device" to stringResource(MR.strings.translation_device),
                        "key" to stringResource(MR.strings.translation_key),
                    ),
                    choices.mode,
                    enabled = { id ->
                        (id != "key" || service.ready("key")) && (id != "device" || service.deviceSupports(choices.to))
                    },
                ) { choices.mode = it }
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant)
                        .clickable { showLettering = true }
                        .padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Thumb(prefs)
                    Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                        Text(stringResource(MR.strings.translation_lettering), fontWeight = FontWeight.SemiBold)
                        Text(
                            letteringSummary(prefs),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Icon(MaterialSymbols.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (state.enabled) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(
                            selected = !state.showOriginal,
                            onClick = { controller.showOriginal(false) },
                            label = { Text(stringResource(MR.strings.translation_book_translated)) },
                        )
                        FilterChip(
                            selected = state.showOriginal,
                            onClick = { controller.showOriginal(true) },
                            label = { Text(stringResource(MR.strings.translation_book_original)) },
                        )
                    }
                    OutlinedButton(
                        onClick = {
                            controller.disable()
                            onDismiss()
                        },
                        Modifier.fillMaxWidth(),
                    ) { Text(stringResource(MR.strings.translation_book_stop)) }
                }
                Row(
                    Modifier.fillMaxWidth().padding(bottom = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    OutlinedButton(onClick = { start(false) }, Modifier.weight(1f).height(52.dp), shape = CircleShape) {
                        Text(stringResource(MR.strings.translation_this_page), fontWeight = FontWeight.Bold)
                    }
                    Button(onClick = { start(true) }, Modifier.weight(1f).height(52.dp)) {
                        Text(stringResource(MR.strings.translation_whole_chapter), fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
    picking?.let { which ->
        val codes = TranslationLanguages.all.map { it.code }
        val all = if (which == "from") listOf(TranslationLanguages.AUTO) + codes else codes
        LanguagePicker(all, { if (which == "from") choices.from = it else choices.to = it }) { picking = null }
    }
}

@Composable
private fun LanguagePicker(codes: List<String>, onPick: (String) -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) } },
        text = {
            LazyColumn {
                items(codes) { code ->
                    ListItem(
                        headlineContent = {
                            Text(
                                if (code == TranslationLanguages.AUTO) {
                                    stringResource(MR.strings.translation_detect)
                                } else {
                                    TranslationLanguageNames.name(code)
                                },
                            )
                        },
                        modifier = Modifier.clickable {
                            onPick(code)
                            onDismiss()
                        },
                    )
                }
            }
        },
    )
}

@Composable
private fun LanguageCard(label: String, value: String, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 10.dp),
    ) {
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontWeight = FontWeight.Bold, maxLines = 1)
    }
}

@Composable
private fun IconCircle(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    Box(
        Modifier
            .size(36.dp)
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            icon,
            null,
            Modifier.size(20.dp),
            tint = MaterialTheme.colorScheme.onSurface.copy(alpha = if (enabled) 1f else 0.4f),
        )
    }
}

/** A small lettered balloon, the sheet's Lettering row preview. */
@Composable
private fun Thumb(prefs: TranslationPreferences) {
    val style = lettering(prefs)
    var image by remember { mutableStateOf<ImageBitmap?>(null) }
    val sample = stringResource(MR.strings.translation_sample_short)
    LaunchedEffect(style, sample) {
        image = withContext(Dispatchers.Default) {
            MangaLetteringPreview.render(style, sample).second.asImageBitmap()
        }
    }
    Box(
        Modifier.width(
            64.dp,
        ).height(44.dp).clip(RoundedCornerShape(8.dp)).background(MaterialTheme.colorScheme.outlineVariant),
    ) {
        image?.let { Image(it, null, Modifier.fillMaxWidth(), contentScale = ContentScale.Crop) }
    }
}
