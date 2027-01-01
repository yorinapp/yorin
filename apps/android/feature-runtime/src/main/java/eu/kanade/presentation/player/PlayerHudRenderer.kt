package eu.kanade.presentation.player

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.unit.dp
import eu.kanade.tachiyomi.ui.player.PlayerPosition
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.player.UpNext
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import yorin.designsystem.theme.YorinFocusTokens

const val TV_PLAYER_SCALE = 1.25f
val TvPlayerSafeHorizontal = YorinFocusTokens.SafeHorizontal / TV_PLAYER_SCALE
val TvPlayerSafeVertical = YorinFocusTokens.SafeVertical / TV_PLAYER_SCALE

data class PlayerHudProps(
    val input: DpadVideoInput,
    val state: PlayerState,
    val position: PlayerPosition,
    val system: PlayerSystemControls,
    val stepSeconds: Int,
    val fullscreen: Boolean,
    val controlsVisible: Boolean,
    val showChrome: Boolean,
    val loading: Boolean,
    val sheet: PlayerSheet?,
    val overlayFocus: FocusRequester?,
    val aboveBar: FocusRequester?,
    val canEnterPip: Boolean,
    val canOpenTitle: Boolean,
    val onAction: (PlayerHudAction) -> Unit,
    val onVisibilityChange: (Boolean) -> Unit,
    val onHide: () -> Unit,
    val onInteract: () -> Unit,
    val onScrubbing: (Boolean) -> Unit,
)

fun interface PlayerHudRenderer {
    @Composable
    fun BoxScope.Render(props: PlayerHudProps)
}

interface PlayerTvOverlayRenderer {
    @Composable
    fun RenderSubtitlesAudio(state: PlayerState, actions: PlayerSheetActions)

    @Composable
    fun BoxScope.RenderNextEpisode(
        upNext: UpNext,
        state: PlayerState,
        onPlay: () -> Unit,
        onCancel: () -> Unit,
        cancelFocus: FocusRequester,
    )
}

class DpadVideoInput {
    val keyFocus = FocusRequester()
    var areaFocused by mutableStateOf(false)
        private set
    private var videoFocused = false
    private var bareSeekTarget by mutableStateOf<Long?>(null)
    private var bareSeekOrigin = 0L
    private var bareSeekRepeats = 0
    private var flash by mutableIntStateOf(0)
    private var flashPlaying by mutableStateOf(false)

    fun modifier(
        state: PlayerState,
        position: PlayerPosition,
        controlsVisible: Boolean,
        stepSeconds: Int,
        onShow: () -> Unit,
        onInteract: () -> Unit,
        onAction: (PlayerHudAction) -> Unit,
    ): Modifier = Modifier
        .focusRequester(keyFocus)
        .onFocusChanged {
            videoFocused = it.isFocused
            areaFocused = it.hasFocus
        }
        .onPreviewKeyEvent {
            onInteract()
            false
        }
        .onKeyEvent { event ->
            if (state.locked || controlsVisible) {
                bareSeekTarget = null
                bareSeekRepeats = 0
                return@onKeyEvent false
            }
            if (event.type == KeyEventType.KeyUp &&
                (event.key == Key.DirectionLeft || event.key == Key.DirectionRight)
            ) {
                val target = bareSeekTarget ?: return@onKeyEvent false
                bareSeekTarget = null
                bareSeekRepeats = 0
                if (!event.nativeKeyEvent.isCanceled) onAction(PlayerHudAction.SeekTo(target))
                return@onKeyEvent true
            }
            if (event.type != KeyEventType.KeyDown) return@onKeyEvent false
            if (event.key == Key.DirectionUp || event.key == Key.DirectionDown) {
                onShow()
                return@onKeyEvent true
            }
            if (!videoFocused) return@onKeyEvent false
            when (event.key) {
                Key.DirectionLeft, Key.DirectionRight -> {
                    val stepMs = stepSeconds * 1000L
                    val dir = if (event.key == Key.DirectionLeft) -1 else 1
                    if (position.durationMs <= 0L) {
                        if (event.nativeKeyEvent.repeatCount == 0) onAction(PlayerHudAction.SeekBy(dir * stepMs))
                    } else {
                        if (bareSeekTarget == null) bareSeekOrigin = position.positionMs
                        bareSeekRepeats++
                        val size = seekStepMs(bareSeekRepeats, stepMs)
                        bareSeekTarget = ((bareSeekTarget ?: position.positionMs) + dir * size)
                            .coerceIn(0L, position.durationMs)
                    }
                }
                Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                    if (event.nativeKeyEvent.repeatCount > 0) return@onKeyEvent true
                    if (state.skipPill != null) {
                        onAction(PlayerHudAction.SkipIntro)
                    } else {
                        flashPlaying = !state.toggleWillPause
                        flash++
                        onAction(PlayerHudAction.TogglePlayPause)
                    }
                }
                else -> return@onKeyEvent false
            }
            true
        }
        .focusable()

    @Composable
    fun Feedback(state: PlayerState, modifier: Modifier) {
        bareSeekTarget?.let { ScrubBubble(it, it - bareSeekOrigin, state.episode?.still ?: state.artworkUrl, modifier) }
        PlayPauseFlash(flash, flashPlaying, modifier)
    }
}

@Composable
fun PlayPauseFlash(tick: Int, playing: Boolean, modifier: Modifier = Modifier) {
    val alpha = remember { Animatable(0f) }
    val scale = remember { Animatable(1f) }
    LaunchedEffect(tick) {
        if (tick == 0) return@LaunchedEffect
        alpha.snapTo(1f)
        scale.snapTo(0.8f)
        launch { scale.animateTo(1.25f, tween(650)) }
        delay(250)
        alpha.animateTo(0f, tween(400))
    }
    if (alpha.value == 0f) return
    Box(
        modifier
            .graphicsLayer {
                this.alpha = alpha.value
                scaleX = scale.value
                scaleY = scale.value
            }
            .size(96.dp)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.55f)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            if (playing) MaterialSymbols.RoundedFilled.PlayArrow else MaterialSymbols.RoundedFilled.Pause,
            contentDescription = null,
            tint = Color.White,
            modifier = Modifier.size(52.dp),
        )
    }
}
