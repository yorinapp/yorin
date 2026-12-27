package eu.kanade.presentation.reader.appbars

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import eu.kanade.presentation.reader.ReaderHudAction
import mihon.app.di.appGraph
import mihon.icons.custommaterialsymbols.CustomMaterialSymbols
import mihon.icons.custommaterialsymbols.rounded.CropOff
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Crop
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.Translate
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvRow
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButton as BarButton

@Composable
fun ReaderBottomBar(
    state: RegularBarsState,
    onAction: (ReaderHudAction) -> Unit,
    modifier: Modifier = Modifier,
    button: @Composable (icon: ImageVector, label: String, onClick: () -> Unit) -> Unit = { icon, label, click ->
        ReaderBarButton(icon, label, click)
    },
    rotation: @Composable () -> Unit = {},
    screenshot: @Composable () -> Unit = {},
) {
    Row(
        modifier = modifier
            .pointerInput(Unit) {}
            .tvRow(),
        horizontalArrangement = Arrangement.SpaceEvenly,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        state.barButtons.forEach { slot ->
            when (slot) {
                BarButton.READING_MODE -> button(state.readingMode.icon, stringResource(MR.strings.viewer)) {
                    onAction(ReaderHudAction.OpenReadingMode)
                }
                BarButton.TRANSLATE -> Box(contentAlignment = Alignment.Center) {
                    button(
                        MaterialSymbols.Rounded.Translate,
                        stringResource(MR.strings.translation_manga_translate_page),
                    ) {
                        onAction(ReaderHudAction.OpenTranslate)
                    }
                    state.translateTip?.invoke()
                }
                BarButton.ROTATION_LOCK -> rotation()
                BarButton.CROP_BORDERS -> if (state.showCrop) {
                    button(
                        if (state.cropEnabled) MaterialSymbols.Rounded.Crop else CustomMaterialSymbols.Rounded.CropOff,
                        stringResource(MR.strings.pref_crop_borders),
                    ) {
                        onAction(ReaderHudAction.ToggleCropBorders)
                    }
                }
                BarButton.AUTO_SCROLL -> if (state.autoScrolling != null) {
                    button(
                        if (state.autoScrolling) {
                            MaterialSymbols.RoundedFilled.Pause
                        } else {
                            MaterialSymbols.RoundedFilled.PlayArrow
                        },
                        stringResource(MR.strings.auto_scroll),
                    ) {
                        onAction(ReaderHudAction.ToggleAutoScroll)
                    }
                }
                BarButton.SCREENSHOT -> screenshot()
            }
        }

        button(MaterialSymbols.Rounded.Settings, stringResource(MR.strings.action_settings)) {
            onAction(ReaderHudAction.OpenSettings)
        }
    }
}

@Composable
internal fun ReaderBarButton(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    enabled: Boolean = true,
    showLabel: Boolean = true,
    restColor: Color = Color.Transparent,
    iconModifier: Modifier = Modifier,
) {
    LocalContext.current.appGraph.readerHudRenderer.Button(
        icon = icon,
        label = label,
        onClick = onClick,
        enabled = enabled,
        showLabel = showLabel,
        restColor = restColor,
        iconModifier = iconModifier,
    )
}
