package eu.kanade.presentation.more.settings.widget

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import tachiyomi.presentation.core.theme.GroupedSectionHeader

/** The small grey header above a settings card, as in iOS grouped lists. */
@Composable
fun PreferenceGroupHeader(title: String, highlighted: Boolean = false) {
    Box(modifier = Modifier.highlightBackground(highlighted)) {
        GroupedSectionHeader(title = title)
    }
}
