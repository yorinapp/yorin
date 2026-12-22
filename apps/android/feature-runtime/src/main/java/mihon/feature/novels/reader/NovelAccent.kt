package mihon.feature.novels.reader

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.graphics.Color

/** The novel reader's accent: the app theme's primary colour, so it follows the chosen palette (light and dark). */
internal val NovelAccent: Color
    @Composable @ReadOnlyComposable
    get() = MaterialTheme.colorScheme.primary

/** Text and icons drawn on [NovelAccent]. */
internal val OnNovelAccent: Color
    @Composable @ReadOnlyComposable
    get() = MaterialTheme.colorScheme.onPrimary
