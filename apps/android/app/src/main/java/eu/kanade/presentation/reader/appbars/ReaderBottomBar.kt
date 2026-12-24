package eu.kanade.presentation.reader.appbars

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.reader.capture.ReaderScreenshotButton
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButton
import eu.kanade.tachiyomi.ui.reader.setting.ReaderOrientation
import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import mihon.icons.custommaterialsymbols.CustomMaterialSymbols
import mihon.icons.custommaterialsymbols.rounded.CropOff
import mihon.icons.custommaterialsymbols.rounded.ScreenshotFrame
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Crop
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.Translate
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/**
 * The Regular bottom bar: [buttons] in order, then Settings. Each icon gets a one-line caption when every caption
 * fits its share of the width, otherwise the bar is icons only.
 */
@Composable
fun ReaderBottomBar(
    buttons: List<ReaderBarButton>,
    readingMode: ReadingMode,
    onClickReadingMode: () -> Unit,
    translated: Boolean,
    onClickTranslate: () -> Unit,
    translateTip: @Composable () -> Unit,
    orientation: ReaderOrientation,
    onClickOrientation: () -> Unit,
    cropEnabled: Boolean,
    onClickCropBorder: () -> Unit,
    onClickSettings: () -> Unit,
    onLongScreenshot: () -> Unit,
    onStyledScreenshot: () -> Unit,
    onPageAsIs: () -> Unit,
    onMakeCard: (() -> Unit)?,
    autoScrolling: Boolean?,
    onToggleAutoScroll: () -> Unit,
    modifier: Modifier = Modifier,
    showRotationLock: Boolean = true,
    showCrop: Boolean = true,
) {
    val shown = buttons.filter {
        when (it) {
            ReaderBarButton.ROTATION_LOCK -> showRotationLock
            ReaderBarButton.CROP_BORDERS -> showCrop
            ReaderBarButton.AUTO_SCROLL -> autoScrolling != null
            else -> true
        }
    }
    val captions = shown.map {
        when (it) {
            ReaderBarButton.READING_MODE -> stringResource(MR.strings.reader_bar_caption_mode)
            ReaderBarButton.TRANSLATE -> stringResource(MR.strings.reader_bar_caption_translate)
            ReaderBarButton.ROTATION_LOCK -> stringResource(MR.strings.rotation_type)
            ReaderBarButton.CROP_BORDERS -> stringResource(MR.strings.reader_bar_caption_crop)
            ReaderBarButton.AUTO_SCROLL -> stringResource(MR.strings.auto_scroll)
            ReaderBarButton.SCREENSHOT -> stringResource(MR.strings.screenshot)
        }
    } + stringResource(MR.strings.action_settings)
    val measurer = rememberTextMeasurer()
    val captionStyle = MaterialTheme.typography.labelSmall

    BoxWithConstraints(modifier = modifier.pointerInput(Unit) {}) {
        val slot = maxWidth / captions.size
        val captioned = with(LocalDensity.current) {
            captions.all { measurer.measure(it, captionStyle, maxLines = 1).size.width.toDp() + 4.dp <= slot }
        }
        val caption: (Int) -> String? = { if (captioned) captions[it] else null }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            shown.forEachIndexed { index, button ->
                when (button) {
                    ReaderBarButton.READING_MODE -> BarSlot(
                        icon = {
                            Icon(readingMode.icon, stringResource(MR.strings.viewer))
                        },
                        caption = caption(index),
                        onClick = onClickReadingMode,
                    )
                    ReaderBarButton.TRANSLATE -> Box {
                        BarSlot(
                            icon = {
                                Icon(
                                    MaterialSymbols.Rounded.Translate,
                                    stringResource(MR.strings.translation_manga_translate_page),
                                    tint = if (translated) {
                                        MaterialTheme.colorScheme.primary
                                    } else {
                                        LocalContentColor.current
                                    },
                                )
                            },
                            caption = caption(index),
                            onClick = onClickTranslate,
                        )
                        translateTip()
                    }
                    ReaderBarButton.ROTATION_LOCK -> BarSlot(
                        icon = { Icon(orientation.icon, stringResource(MR.strings.rotation_type)) },
                        caption = caption(index),
                        onClick = onClickOrientation,
                    )
                    ReaderBarButton.CROP_BORDERS -> BarSlot(
                        icon = {
                            Icon(
                                if (cropEnabled) {
                                    MaterialSymbols.Rounded.Crop
                                } else {
                                    CustomMaterialSymbols.Rounded.CropOff
                                },
                                stringResource(MR.strings.pref_crop_borders),
                            )
                        },
                        caption = caption(index),
                        onClick = onClickCropBorder,
                    )
                    ReaderBarButton.AUTO_SCROLL -> BarSlot(
                        icon = {
                            Icon(
                                if (autoScrolling == true) {
                                    MaterialSymbols.RoundedFilled.Pause
                                } else {
                                    MaterialSymbols.RoundedFilled.PlayArrow
                                },
                                stringResource(MR.strings.auto_scroll),
                            )
                        },
                        caption = caption(index),
                        onClick = onToggleAutoScroll,
                    )
                    ReaderBarButton.SCREENSHOT -> ReaderScreenshotButton(
                        onLongScreenshot = onLongScreenshot,
                        onStyledScreenshot = onStyledScreenshot,
                        onPageAsIs = onPageAsIs,
                        onMakeCard = onMakeCard,
                        trigger = { onClick ->
                            BarSlot(
                                icon = {
                                    Icon(
                                        CustomMaterialSymbols.Rounded.ScreenshotFrame,
                                        stringResource(MR.strings.screenshot),
                                    )
                                },
                                caption = caption(index),
                                onClick = onClick,
                            )
                        },
                    )
                }
            }
            BarSlot(
                icon = { Icon(MaterialSymbols.Rounded.Settings, stringResource(MR.strings.action_settings)) },
                caption = caption(shown.size),
                onClick = onClickSettings,
            )
        }
    }
}

/** An icon button with its one-line caption under it, when there is one. */
@Composable
fun BarSlot(icon: @Composable () -> Unit, caption: String?, onClick: () -> Unit) {
    val captionStyle = MaterialTheme.typography.labelSmall
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        IconButton(onClick = onClick) { icon() }
        if (caption != null) {
            Text(
                text = caption,
                style = captionStyle,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier.padding(bottom = 2.dp),
                overflow = TextOverflow.Clip,
                textAlign = TextAlign.Center,
            )
        }
    }
}
