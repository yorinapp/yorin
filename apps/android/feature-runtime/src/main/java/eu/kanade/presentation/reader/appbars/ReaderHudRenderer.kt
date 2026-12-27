package eu.kanade.presentation.reader.appbars

import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import eu.kanade.presentation.reader.ReaderHudAction

fun interface ReaderHudRenderer {
    @Composable
    fun Render(state: RegularBarsState, onAction: (ReaderHudAction) -> Unit)

    @Composable
    fun Button(
        icon: ImageVector,
        label: String,
        onClick: () -> Unit,
        enabled: Boolean = true,
        showLabel: Boolean = true,
        restColor: Color = Color.Transparent,
        iconModifier: Modifier = Modifier,
    ) {
        IconButton(onClick = onClick, enabled = enabled) {
            Icon(imageVector = icon, contentDescription = label, modifier = iconModifier)
        }
    }
}
