package eu.kanade.presentation.player

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.tachiyomi.ui.player.PlayerGestures
import eu.kanade.tachiyomi.ui.player.PlayerPhase
import eu.kanade.tachiyomi.ui.player.PlayerPosition
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.player.PlayerToast
import eu.kanade.tachiyomi.ui.player.PlayingFrom
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.feature.media.switcher.PlayingFromLine
import mihon.feature.media.ui.detail.StreamGroups
import mihon.feature.media.ui.detail.rememberAddonLogos
import mihon.feature.titles.displayTitle
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.FastForward
import mihon.icons.materialsymbols.rounded.FormatListNumbered
import mihon.icons.materialsymbols.rounded.HighQuality
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.rounded.Info
import mihon.icons.materialsymbols.rounded.Replay
import mihon.icons.materialsymbols.rounded.Speed
import mihon.icons.materialsymbols.rounded.Subtitles
import mihon.icons.materialsymbols.rounded.Tune
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import mihon.icons.materialsymbols.roundedfilled.SkipNext
import mihon.icons.materialsymbols.roundedfilled.SkipPrevious
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.theme.YorinFocusTokens

@Composable
fun BoxScope.DpadPlayerControls(
    input: DpadVideoInput,
    state: PlayerState,
    position: PlayerPosition,
    seekSeconds: Int,
    showChrome: Boolean,
    loading: Boolean,
    sheet: PlayerSheet?,
    overlayFocus: FocusRequester?,
    aboveBar: FocusRequester?,
    canOpenTitle: Boolean,
    onAction: (PlayerHudAction) -> Unit,
    onHide: () -> Unit,
    onInteract: () -> Unit,
    onScrubbing: (Boolean) -> Unit,
) {
    val sheetOpen = sheet != null
    val playFocus = remember { FocusRequester() }
    val sheetFocus = remember { FocusRequester() }
    LaunchedEffect(loading) { if (loading) onHide() }
    BackHandler(enabled = showChrome && !sheetOpen, onBack = onHide)
    BackHandler(
        enabled = !showChrome && !sheetOpen && !loading && !state.locked && state.subtitleSync == null &&
            state.phase != PlayerPhase.FAILED,
    ) {
        onAction(if (state.toast == PlayerToast.ConfirmExit) PlayerHudAction.Back else PlayerHudAction.ConfirmExit)
    }
    val defaultFocus = overlayFocus ?: if (showChrome) playFocus else input.keyFocus
    var lastSheet by remember { mutableStateOf<PlayerSheet?>(null) }
    LaunchedEffect(showChrome, overlayFocus) {
        if (sheet != null) return@LaunchedEffect
        // The controls fade in over a few frames: keep asking until the target has focus.
        repeat(3) {
            withFrameNanos {}
            runCatching { defaultFocus.requestFocus() }
        }
    }
    LaunchedEffect(sheet) {
        if (sheet != null) {
            lastSheet = if (sheet == PlayerSheet.SUBTITLE_STYLE || sheet == PlayerSheet.TRANSLATE) {
                PlayerSheet.AUDIO_SUBS
            } else {
                sheet
            }
            return@LaunchedEffect
        }
        if (lastSheet == null) return@LaunchedEffect
        val target = overlayFocus ?: if (showChrome) sheetFocus else input.keyFocus
        repeat(3) {
            withFrameNanos {}
            runCatching { target.requestFocus() }
        }
    }
    LaunchedEffect(input.areaFocused, sheetOpen) {
        if (input.areaFocused || sheetOpen) return@LaunchedEffect
        // What held focus went away (a pill or card that timed out): the remote needs somewhere to land.
        repeat(2) { withFrameNanos {} }
        runCatching { defaultFocus.requestFocus() }
    }
    input.Feedback(state, Modifier.align(Alignment.Center))
    AnimatedVisibility(visible = showChrome, enter = fadeIn(), exit = fadeOut()) {
        DpadChrome(
            state = state,
            position = position,
            seekSeconds = seekSeconds,
            playFocus = playFocus,
            sheetFocus = sheetFocus,
            lastSheet = lastSheet,
            aboveBar = aboveBar,
            canOpenTitle = canOpenTitle,
            onAction = onAction,
            onHide = onHide,
            onInteract = onInteract,
            onScrubbing = onScrubbing,
        )
    }
}

@Composable
private fun DpadChrome(
    state: PlayerState,
    position: PlayerPosition,
    seekSeconds: Int,
    playFocus: FocusRequester,
    sheetFocus: FocusRequester,
    lastSheet: PlayerSheet?,
    aboveBar: FocusRequester?,
    canOpenTitle: Boolean,
    onAction: (PlayerHudAction) -> Unit,
    onHide: () -> Unit,
    onInteract: () -> Unit,
    onScrubbing: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val seekMs = seekSeconds * 1000L
    val titleFocus = remember { FocusRequester() }
    // Up past the top control puts the controls away, back to just the video.
    val hideOnUp = Modifier.onPreviewKeyEvent { event ->
        if (event.type == KeyEventType.KeyDown && event.key == Key.DirectionUp) {
            onHide()
            true
        } else {
            false
        }
    }
    fun Modifier.sheetButton(sheet: PlayerSheet) = if (lastSheet == sheet) focusRequester(sheetFocus) else this
    Box(
        modifier
            .fillMaxSize()
            .background(
                Brush.verticalGradient(
                    0f to Color.Black.copy(alpha = 0.55f),
                    0.25f to Color.Transparent,
                    0.55f to Color.Transparent,
                    1f to Color.Black.copy(alpha = 0.85f),
                ),
            ),
    ) {
        if (canOpenTitle) {
            TvPlayerButton(
                MaterialSymbols.Rounded.Info,
                stringResource(MR.strings.tvui_title_page),
                null,
                Modifier
                    .align(Alignment.TopStart)
                    .padding(horizontal = TvPlayerSafeHorizontal, vertical = TvPlayerSafeVertical)
                    .focusRequester(titleFocus)
                    .focusProperties { down = playFocus }
                    .then(hideOnUp),
                onClick = { onAction(PlayerHudAction.OpenTitle) },
            )
        }
        Column(
            Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .padding(horizontal = TvPlayerSafeHorizontal, vertical = TvPlayerSafeVertical),
        ) {
            val line = if (state.single) "" else episodeLine(state.episode)
            Text(
                displayTitle(state.title, state.titleKind),
                color = Color.White,
                fontSize = 22.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (line.isNotEmpty()) {
                Text(
                    line,
                    color = Color.White.copy(alpha = 0.75f),
                    fontSize = 15.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
            PlayingFrom.resolve(
                state.activeStream?.let(StreamGroups::provider),
                state.sourceChoices,
                rememberAddonLogos(),
            )?.let {
                PlayingFromLine(it.name, it.kind, it.icon, Color.White, 15.sp)
            }
            state.torrent?.let { TorrentChip(it, fontSize = 14.sp) }
            val upTarget = aboveBar ?: titleFocus.takeIf { canOpenTitle }
            TvSeekBar(
                position = position,
                stepMs = seekMs,
                onSeekTo = { onAction(PlayerHudAction.SeekTo(it)) },
                onInteract = onInteract,
                onScrubbing = onScrubbing,
                modifier = Modifier
                    .padding(top = 12.dp)
                    // Down always lands on Play/Pause, not on whichever button sits under the bar's middle.
                    .focusProperties {
                        down = playFocus
                        if (upTarget != null) up = upTarget
                    }
                    .then(if (upTarget == null) hideOnUp else Modifier),
            )
            Row(
                Modifier
                    .fillMaxWidth()
                    // The focused button's expanded label can push the row beyond the viewport.
                    .horizontalScroll(rememberScrollState())
                    .padding(vertical = 8.dp, horizontal = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TvPlayerButton(
                    icon = if (state.toggleWillPause) {
                        MaterialSymbols.RoundedFilled.Pause
                    } else {
                        MaterialSymbols.RoundedFilled.PlayArrow
                    },
                    label = null,
                    description = stringResource(
                        if (state.toggleWillPause) MR.strings.player_pause else MR.strings.player_play,
                    ),
                    onClick = { onAction(PlayerHudAction.TogglePlayPause) },
                    modifier = Modifier.focusRequester(playFocus),
                )
                TvPlayerButton(MaterialSymbols.Rounded.Replay, "$seekSeconds", null) {
                    onAction(PlayerHudAction.SeekTo((position.positionMs - seekMs).coerceAtLeast(0)))
                }
                TvPlayerButton(MaterialSymbols.Rounded.FastForward, "$seekSeconds", null) {
                    onAction(PlayerHudAction.SeekTo(position.positionMs + seekMs))
                }
                if (state.hasPreviousEpisode) {
                    TvPlayerButton(
                        MaterialSymbols.RoundedFilled.SkipPrevious,
                        stringResource(MR.strings.player_previous),
                        null,
                        onClick = { onAction(PlayerHudAction.PreviousEpisode) },
                    )
                }
                if (state.hasNextEpisode) {
                    TvPlayerButton(
                        MaterialSymbols.RoundedFilled.SkipNext,
                        stringResource(MR.strings.player_next_short),
                        null,
                        onClick = { onAction(PlayerHudAction.NextEpisode) },
                    )
                }
                Spacer(Modifier.weight(1f))
                TvPlayerButton(
                    MaterialSymbols.Rounded.Speed,
                    if (state.rate == 1f) stringResource(MR.strings.player_speed) else "${formatRate(state.rate)}×",
                    null,
                    Modifier.sheetButton(PlayerSheet.SPEED),
                ) { onAction(PlayerHudAction.OpenPanel(PlayerSheet.SPEED)) }
                TvPlayerButton(
                    MaterialSymbols.Rounded.Subtitles,
                    stringResource(MR.strings.player_audio_subs),
                    null,
                    Modifier.sheetButton(PlayerSheet.AUDIO_SUBS),
                ) { onAction(PlayerHudAction.OpenPanel(PlayerSheet.AUDIO_SUBS)) }
                if (state.qualities.size > 1) {
                    TvPlayerButton(
                        MaterialSymbols.Rounded.HighQuality,
                        qualityLabel(state),
                        null,
                        Modifier.sheetButton(PlayerSheet.QUALITY),
                    ) { onAction(PlayerHudAction.OpenPanel(PlayerSheet.QUALITY)) }
                }
                TvPlayerButton(
                    MaterialSymbols.Rounded.Hub,
                    stringResource(MR.strings.player_sources),
                    null,
                    Modifier.sheetButton(PlayerSheet.SOURCES),
                ) { onAction(PlayerHudAction.OpenPanel(PlayerSheet.SOURCES)) }
                if (!state.single && state.episodes.size > 1) {
                    TvPlayerButton(
                        MaterialSymbols.Rounded.FormatListNumbered,
                        stringResource(MR.strings.player_episodes),
                        null,
                        Modifier.sheetButton(PlayerSheet.EPISODES),
                    ) { onAction(PlayerHudAction.OpenPanel(PlayerSheet.EPISODES)) }
                }
                TvPlayerButton(
                    MaterialSymbols.Rounded.Tune,
                    null,
                    stringResource(MR.strings.player_more),
                    Modifier.sheetButton(PlayerSheet.MORE),
                ) { onAction(PlayerHudAction.OpenPanel(PlayerSheet.MORE)) }
            }
        }
    }
}

/**
 * The progress bar as one focusable control: Left and Right move a preview point (faster while held), shown with
 * its time over the bar, and the player seeks there once the keys rest or on OK.
 */
@Composable
private fun TvSeekBar(
    position: PlayerPosition,
    stepMs: Long,
    onSeekTo: (Long) -> Unit,
    onInteract: () -> Unit,
    onScrubbing: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    var target by remember { mutableStateOf<Long?>(null) }
    var repeats by remember { mutableStateOf(0) }
    val duration = position.durationMs
    LaunchedEffect(target) {
        val pending = target ?: return@LaunchedEffect
        delay(COMMIT_DELAY_MS)
        onSeekTo(pending)
        target = null
        repeats = 0
    }
    LaunchedEffect(target != null) { onScrubbing(target != null) }
    val shown = target ?: position.positionMs
    val fraction = if (duration > 0) (shown.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val buffered = if (duration > 0) (position.bufferedMs.toFloat() / duration).coerceIn(0f, 1f) else 0f
    val seekLabel = "${PlayerGestures.formatTime(shown)} / ${
        if (duration > 0) PlayerGestures.formatTime(duration) else "--:--"
    }"

    Column(modifier.fillMaxWidth()) {
        BoxWithConstraints(
            Modifier
                .fillMaxWidth()
                .height(36.dp)
                .semantics {
                    contentDescription = seekLabel
                    progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f)
                }
                .onKeyEvent { event ->
                    val step = when (event.key) {
                        Key.DirectionLeft -> -1
                        Key.DirectionRight -> 1
                        Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                            if (event.type == KeyEventType.KeyUp) {
                                target?.let(onSeekTo)
                                target = null
                                repeats = 0
                            }
                            return@onKeyEvent target != null
                        }
                        else -> return@onKeyEvent false
                    }
                    if (duration <= 0) return@onKeyEvent true
                    if (event.type == KeyEventType.KeyDown) {
                        onInteract()
                        repeats++
                        val size = seekStepMs(repeats, stepMs)
                        target = ((target ?: position.positionMs) + step * size).coerceIn(0, duration)
                    }
                    true
                }
                .focusable(interactionSource = interaction),
            contentAlignment = Alignment.CenterStart,
        ) {
            val track = if (focused) 8.dp else 5.dp
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(track)
                    .clip(CircleShape)
                    .background(Color.White.copy(alpha = 0.25f)),
            ) {
                Box(
                    Modifier
                        .fillMaxHeight()
                        .fillMaxWidth(buffered)
                        .background(Color.White.copy(alpha = 0.3f)),
                )
                Box(
                    Modifier
                        .fillMaxHeight()
                        .fillMaxWidth(fraction)
                        .background(Color.White),
                )
            }
            if (focused) {
                val knob = 18.dp
                Box(
                    Modifier
                        .offset(x = (maxWidth * fraction - knob / 2).coerceIn(0.dp, maxWidth - knob))
                        .size(knob)
                        .background(Color.White, CircleShape),
                )
            }
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                PlayerGestures.formatTime(shown),
                color = if (target != null) Color.Black else Color.White,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .background(if (target != null) Color.White else Color.Transparent, RoundedCornerShape(6.dp))
                    .padding(horizontal = if (target != null) 8.dp else 0.dp, vertical = 2.dp),
            )
            target?.let {
                val delta = it - position.positionMs
                Text(
                    (if (delta >= 0) "+" else "−") + PlayerGestures.formatTime(kotlin.math.abs(delta)),
                    color = Color.White.copy(alpha = 0.75f),
                    fontSize = 15.sp,
                    modifier = Modifier.padding(start = 10.dp),
                )
            }
            Spacer(Modifier.weight(1f))
            Text(
                if (duration > 0) PlayerGestures.formatTime(duration) else "--:--",
                color = Color.White.copy(alpha = 0.75f),
                fontSize = 16.sp,
            )
        }
    }
}

/** A pill: translucent at rest, filled white with dark content while focused. */
@Composable
private fun TvPlayerButton(
    icon: ImageVector,
    label: String?,
    description: String?,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    var focused by remember { mutableStateOf(false) }
    val content = if (focused) YorinFocusTokens.FocusContent else Color.White
    // Icons at rest, the focused one names itself: the whole row fits the screen and still says what OK does.
    val shownLabel = label?.takeIf { focused || it.length <= 3 }
    Row(
        modifier
            .onFocusChanged { focused = it.isFocused }
            .clip(RoundedCornerShape(50))
            .background(if (focused) YorinFocusTokens.FocusFill else Color.White.copy(alpha = 0.14f))
            // No indication: the fill is the focus, and the app's TV ring would draw over it.
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .animateContentSize()
            .padding(horizontal = if (shownLabel == null) 12.dp else 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = description ?: label, tint = content, modifier = Modifier.size(22.dp))
        if (shownLabel != null) {
            Spacer(Modifier.width(6.dp))
            Text(shownLabel, color = content, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    }
}

private const val COMMIT_DELAY_MS = 700L
