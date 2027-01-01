package eu.kanade.tachiyomi.ui.recents

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf

class RecentsHeader(
    val title: String,
    val picker: @Composable () -> Unit,
)

val LocalRecentsHeader = staticCompositionLocalOf<RecentsHeader?> { null }
