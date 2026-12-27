package yorin.designsystem.theme

import androidx.compose.foundation.LocalIndication
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import tachiyomi.presentation.core.components.TvFocusRing
import tachiyomi.presentation.core.theme.IosShapes
import tachiyomi.presentation.core.theme.iosTypography
import yorin.core.capabilities.DeviceCapabilities
import androidx.tv.material3.MaterialTheme as TvTheme

@Composable
fun YorinTheme(
    capabilities: DeviceCapabilities,
    colorScheme: ColorScheme,
    typography: Typography = iosTypography(),
    shapes: Shapes = IosShapes,
    isAmoled: Boolean = false,
    content: @Composable () -> Unit,
) {
    val dpad = capabilities.isDpad
    val colors = remember(colorScheme, dpad, isAmoled) {
        if (dpad) colorScheme.forDpad(isAmoled) else colorScheme
    }
    val type = remember(typography, dpad) { if (dpad) typography.forDpad() else typography }
    CompositionLocalProvider(
        LocalDeviceCapabilities provides capabilities,
    ) {
        TvTheme(
            colorScheme = remember(colors) { colors.toTvColors() },
            typography = remember(type) { type.toTvTypography() },
        ) {
            MaterialTheme(colorScheme = colors, typography = type, shapes = shapes) {
                if (dpad) {
                    CompositionLocalProvider(LocalIndication provides YorinFocusIndication()) {
                        TvFocusRing(content)
                    }
                } else {
                    content()
                }
            }
        }
    }
}
