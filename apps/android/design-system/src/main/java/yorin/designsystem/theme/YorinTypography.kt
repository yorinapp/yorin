package yorin.designsystem.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Typography as TvTypography

private fun TextStyle.forDistance(): TextStyle {
    val size = (fontSize.value * 1.15f).coerceAtLeast(14f)
    return copy(fontSize = size.sp, lineHeight = (lineHeight.value * 1.15f).coerceAtLeast(size * 1.25f).sp)
}

internal fun Typography.forDpad() = copy(
    displayLarge = displayLarge.forDistance(),
    displayMedium = displayMedium.forDistance(),
    displaySmall = displaySmall.forDistance(),
    headlineLarge = headlineLarge.forDistance(),
    headlineMedium = headlineMedium.forDistance(),
    headlineSmall = headlineSmall.forDistance(),
    titleLarge = titleLarge.forDistance(),
    titleMedium = titleMedium.forDistance(),
    titleSmall = titleSmall.forDistance(),
    bodyLarge = bodyLarge.forDistance(),
    bodyMedium = bodyMedium.forDistance(),
    bodySmall = bodySmall.forDistance(),
    labelLarge = labelLarge.forDistance(),
    labelMedium = labelMedium.forDistance(),
    labelSmall = labelSmall.forDistance(),
)

internal fun Typography.toTvTypography() = TvTypography(
    displayLarge = displayLarge,
    displayMedium = displayMedium,
    displaySmall = displaySmall,
    headlineLarge = headlineLarge,
    headlineMedium = headlineMedium,
    headlineSmall = headlineSmall,
    titleLarge = titleLarge,
    titleMedium = titleMedium,
    titleSmall = titleSmall,
    bodyLarge = bodyLarge,
    bodyMedium = bodyMedium,
    bodySmall = bodySmall,
    labelLarge = labelLarge,
    labelMedium = labelMedium,
    labelSmall = labelSmall,
)
