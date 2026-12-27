package eu.kanade.presentation.reader.appbars

import androidx.compose.foundation.clickable
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import eu.kanade.presentation.reader.ReaderHudAction
import eu.kanade.presentation.reader.capture.ReaderScreenshotButton
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.theme.LocalDeviceCapabilities

@Composable
fun TouchReaderOverlay(state: RegularBarsState, onAction: (ReaderHudAction) -> Unit) {
    RegularReaderLayout(
        state,
        onAction,
        titleModifier = Modifier.clickable { onAction(ReaderHudAction.OpenChapters) },
    ) { modifier ->
        ReaderBottomBar(
            state = state,
            onAction = onAction,
            modifier = modifier,
            button = { icon, label, click -> TouchReaderButton(icon, label, click) },
            rotation = {
                if (state.showRotationLock && LocalDeviceCapabilities.current.supportsOrientationLock) {
                    TouchReaderButton(state.orientation.icon, stringResource(MR.strings.rotation_type)) {
                        onAction(ReaderHudAction.OpenRotation)
                    }
                }
            },
            screenshot = {
                ReaderScreenshotButton(
                    onLongScreenshot = { onAction(ReaderHudAction.CaptureLongScreenshot) },
                    onStyledScreenshot = { onAction(ReaderHudAction.CaptureScreenshot) },
                    onPageAsIs = { onAction(ReaderHudAction.OpenPageActions) },
                    onMakeCard = if (state.canMakeCard) ({ onAction(ReaderHudAction.MakeCard) }) else null,
                )
            },
        )
    }
}

@Composable
internal fun TouchReaderButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    IconButton(onClick = onClick) {
        Icon(imageVector = icon, contentDescription = label)
    }
}
