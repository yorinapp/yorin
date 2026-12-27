package eu.kanade.presentation.reader.appbars

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.reader.ReaderHudAction
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvRow

object DpadReaderOverlay : ReaderHudRenderer {
    @Composable
    override fun Render(state: RegularBarsState, onAction: (ReaderHudAction) -> Unit) {
        RegularReaderLayout(state, onAction) { modifier ->
            val focus = if (state.showSlider && state.totalPages > 1) Modifier else Modifier.tvFocusOnEnter()
            ReaderBottomBar(
                state = state,
                onAction = onAction,
                modifier = modifier.then(focus).tvRow().padding(vertical = 8.dp),
                button = { icon, label, click -> Button(icon, label, click) },
            )
        }
    }

    @Composable
    override fun Button(
        icon: ImageVector,
        label: String,
        onClick: () -> Unit,
        enabled: Boolean,
        showLabel: Boolean,
        restColor: Color,
        iconModifier: Modifier,
    ) {
        var focused by remember { mutableStateOf(false) }
        val progress by animateFloatAsState(if (focused) 1f else 0f, tween(150), label = "readerBarFocus")
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(
                modifier = Modifier
                    .graphicsLayer {
                        scaleX = 1f + 0.1f * progress
                        scaleY = scaleX
                    }
                    .size(48.dp)
                    .onFocusChanged { focused = it.isFocused }
                    .clip(CircleShape)
                    .background(lerp(restColor, Color.White, progress))
                    .clickable(
                        enabled = enabled,
                        interactionSource = null,
                        indication = null,
                        role = Role.Button,
                        onClick = onClick,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = label,
                    tint = lerp(LocalContentColor.current, Color.Black, progress)
                        .copy(alpha = if (enabled) 1f else DISABLED_ALPHA),
                    modifier = iconModifier,
                )
            }
            if (showLabel) {
                Text(
                    text = label,
                    style = MaterialTheme.typography.labelMedium,
                    maxLines = 1,
                    softWrap = false,
                    modifier = Modifier
                        .padding(top = 4.dp)
                        // Takes no width, so a long label never resizes or moves its neighbours.
                        .layout { measurable, constraints ->
                            val placeable = measurable.measure(
                                constraints.copy(minWidth = 0, maxWidth = Constraints.Infinity),
                            )
                            layout(0, placeable.height) { placeable.place(-placeable.width / 2, 0) }
                        }
                        .graphicsLayer { alpha = progress }
                        .clearAndSetSemantics {},
                )
            }
        }
    }
}

private const val DISABLED_ALPHA = 0.38f
