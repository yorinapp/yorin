package eu.kanade.presentation.player

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import yorin.designsystem.theme.LocalDeviceCapabilities
import yorin.designsystem.theme.YorinFocusTokens

/** The Sources and Episodes panel's share of a TV screen's width. */
private const val TV_PANEL_FRACTION = 0.33f

/** iOS `PlayerSidePanel`: dark glass on the right, over the video, with a light scrim that closes it. */
@Composable
internal fun PlayerSidePanel(sheet: PlayerSheet?, onDismiss: () -> Unit, content: @Composable () -> Unit) {
    val visible = sheet != null
    // Only a tap closes it: on TV a clickable scrim or panel would take focus, and OK on it would close the panel.
    val isTv = !LocalDeviceCapabilities.current.supportsTouchGestures
    AnimatedVisibility(visible = visible, enter = fadeIn(), exit = fadeOut()) {
        Box(
            Modifier
                .fillMaxSize()
                .then(
                    if (isTv) {
                        Modifier.background(YorinFocusTokens.SidePanelScrim)
                    } else {
                        Modifier
                            .background(Color.Black.copy(alpha = 0.25f))
                            .focusProperties { canFocus = false }
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                                onClick = onDismiss,
                            )
                    },
                ),
        )
    }
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        // A third of a TV screen: its rows are read from across the room, but the video stays in view.
        val tvWidth = maxWidth * TV_PANEL_FRACTION + TvPlayerSafeHorizontal
        AnimatedVisibility(
            visible = visible,
            enter = slideInHorizontally { it },
            exit = slideOutHorizontally { it },
        ) {
            Box(
                Modifier
                    .width(if (isTv) tvWidth else 360.dp)
                    .fillMaxHeight()
                    // No backdrop blur over video here, so the panel is near-opaque where iOS frosts.
                    .background(if (isTv) YorinFocusTokens.SidePanelColor else Color(0xFF1C1C1E).copy(alpha = 0.96f))
                    .windowInsetsPadding(WindowInsets.displayCutout)
                    .then(
                        if (isTv) {
                            Modifier.padding(
                                top = TvPlayerSafeVertical,
                                end = TvPlayerSafeHorizontal,
                                bottom = TvPlayerSafeVertical,
                            )
                        } else {
                            Modifier
                                .padding(top = 8.dp)
                                .focusProperties { canFocus = false }
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null,
                                ) {}
                        },
                    ),
            ) {
                val panelFocus = remember { FocusRequester() }
                LaunchedEffect(sheet) {
                    if (sheet == null) return@LaunchedEffect
                    withFrameNanos {}
                    panelFocus.requestFocus()
                }
                Box(
                    Modifier
                        .focusRequester(panelFocus)
                        // The controls stay up beside the panel; the D-pad reaching them would leave the panel open
                        .focusProperties {
                            onExit = { if (requestedFocusDirection != FocusDirection.Enter) cancelFocusChange() }
                        }
                        .focusGroup(),
                ) { content() }
            }
        }
    }
}
