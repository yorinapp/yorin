package yorin.designsystem.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.tv.material3.darkColorScheme
import tachiyomi.presentation.core.theme.iosGrouped

internal fun ColorScheme.forDpad(isAmoled: Boolean): ColorScheme {
    val base = if (onSurface.luminance() < 0.5f) {
        androidx.compose.material3.darkColorScheme(primary = primary, onPrimary = onPrimary)
    } else {
        this
    }
    return base.copy(background = if (isAmoled) Color.Black else YorinFocusTokens.TvBackgroundColor)
        .iosGrouped(isDark = true)
}

internal fun ColorScheme.toTvColors() = darkColorScheme(
    primary = primary,
    onPrimary = onPrimary,
    primaryContainer = primaryContainer,
    onPrimaryContainer = onPrimaryContainer,
    inversePrimary = inversePrimary,
    secondary = secondary,
    onSecondary = onSecondary,
    secondaryContainer = secondaryContainer,
    onSecondaryContainer = onSecondaryContainer,
    tertiary = tertiary,
    onTertiary = onTertiary,
    tertiaryContainer = tertiaryContainer,
    onTertiaryContainer = onTertiaryContainer,
    background = background,
    onBackground = onBackground,
    surface = surface,
    onSurface = onSurface,
    surfaceVariant = surfaceVariant,
    onSurfaceVariant = onSurfaceVariant,
    surfaceTint = surfaceTint,
    inverseSurface = inverseSurface,
    inverseOnSurface = inverseOnSurface,
    error = error,
    onError = onError,
    errorContainer = errorContainer,
    onErrorContainer = onErrorContainer,
    scrim = scrim,
    border = outline,
    borderVariant = outlineVariant,
)
