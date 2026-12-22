package eu.kanade.presentation.player

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.tachiyomi.ui.player.PlayerPosition
import eu.kanade.tachiyomi.ui.player.PlayerState
import kotlinx.coroutines.delay
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Lock
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

@Composable
fun BoxScope.TouchPlayerControls(
    state: PlayerState,
    position: PlayerPosition,
    system: PlayerSystemControls,
    stepSeconds: Int,
    fullscreen: Boolean,
    controlsVisible: Boolean,
    showChrome: Boolean,
    canEnterPip: Boolean,
    onAction: (PlayerHudAction) -> Unit,
    onVisibilityChange: (Boolean) -> Unit,
    onScrubbing: (Boolean) -> Unit,
) {
    val gestures = remember { GestureUiState() }
    val currentPosition by rememberUpdatedState(position)
    val zoom by rememberUpdatedState(state.zoom)
    val visible by rememberUpdatedState(controlsVisible)
    var unlockVisible by remember { mutableStateOf(false) }
    LaunchedEffect(unlockVisible) {
        if (unlockVisible) {
            delay(2_500)
            unlockVisible = false
        }
    }
    PlayerGestureLayer(
        ui = gestures,
        locked = state.locked,
        controlsVisible = controlsVisible,
        stepSeconds = stepSeconds,
        positionMs = { currentPosition.positionMs },
        durationMs = { currentPosition.durationMs },
        zoom = { zoom },
        system = system,
        onShowControls = onVisibilityChange,
        onToggleControls = { onVisibilityChange(!visible) },
        onLockedTap = { unlockVisible = true },
        onSeekBy = { onAction(PlayerHudAction.SeekBy(it)) },
        onSeekTo = { onAction(PlayerHudAction.SeekTo(it)) },
        onBoost = { onAction(PlayerHudAction.HoldBoost(it)) },
        onZoom = { onAction(PlayerHudAction.SetZoom(it)) },
    )
    SeekRipple(gestures.seekSide, gestures.seekTotal, gestures.seekTick)

    Column(
        modifier = Modifier.align(Alignment.Center),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        gestures.levelKind?.let { kind ->
            LevelHud(
                label = stringResource(
                    if (kind == LevelKind.BRIGHTNESS) MR.strings.player_brightness else MR.strings.player_volume,
                ),
                level = gestures.level,
                max = if (kind == LevelKind.BRIGHTNESS) 1f else system.maxVolume,
            )
        }
        gestures.scrubTarget?.let { ScrubBubble(it, gestures.scrubDelta, state.episode?.still ?: state.artworkUrl) }
    }
    if (state.boosting) BoostBadge(Modifier.align(Alignment.TopCenter).padding(top = 24.dp))

    val cutout = if (fullscreen) Modifier.windowInsetsPadding(WindowInsets.displayCutout) else Modifier
    AnimatedVisibility(visible = showChrome, enter = fadeIn(), exit = fadeOut()) {
        Box(Modifier.fillMaxSize().background(ControlsScrim)) {
            Column(
                Modifier
                    .fillMaxSize()
                    .then(cutout)
                    .padding(
                        horizontal = if (fullscreen) 24.dp else 10.dp,
                        vertical = if (fullscreen) 14.dp else 6.dp,
                    ),
            ) {
                PlayerTopBar(
                    state = state,
                    fullscreen = fullscreen,
                    onBack = { onAction(PlayerHudAction.Back) },
                    onLock = {
                        onAction(PlayerHudAction.ToggleLock)
                        unlockVisible = true
                    },
                    onSettings = { onAction(PlayerHudAction.OpenPanel(PlayerSheet.MORE)) },
                    onPip = if (canEnterPip) ({ onAction(PlayerHudAction.EnterPip) }) else null,
                )
                Spacer(Modifier.weight(1f))
                PlayerBottomBar(
                    state = state,
                    position = position,
                    fullscreen = fullscreen,
                    onSeek = { onAction(PlayerHudAction.SeekTo(it)) },
                    onScrubbing = onScrubbing,
                    onSheet = { onAction(PlayerHudAction.OpenPanel(it)) },
                    onCycleFit = { onAction(PlayerHudAction.CycleResizeMode) },
                    onToggleFullscreen = { onAction(PlayerHudAction.ToggleFullscreen) },
                )
            }
            PlayerCenterControls(
                state = state,
                hasNext = state.episodes.indexOfFirst { it.id == state.episode?.id } in
                    0 until state.episodes.lastIndex,
                compact = !fullscreen,
                onPrevious = { onAction(PlayerHudAction.PreviousEpisode) },
                onTogglePlay = { onAction(PlayerHudAction.TogglePlayPause) },
                onNext = { onAction(PlayerHudAction.NextEpisode) },
                modifier = Modifier.align(Alignment.Center),
            )
        }
    }

    if (state.locked) {
        AnimatedVisibility(
            visible = unlockVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.Center),
        ) {
            Row(
                modifier = Modifier
                    .readerGlass(RoundedCornerShape(50))
                    .clickable {
                        onAction(PlayerHudAction.ToggleLock)
                        onVisibilityChange(true)
                    }
                    .padding(horizontal = 18.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(MaterialSymbols.Rounded.Lock, contentDescription = null, tint = Color.White)
                Spacer(Modifier.width(8.dp))
                Text(
                    stringResource(MR.strings.player_unlock),
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 15.sp,
                    color = Color.White,
                )
            }
        }
    }
}
