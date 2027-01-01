package eu.kanade.presentation.player

import android.icu.text.MeasureFormat
import android.icu.text.NumberFormat
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import eu.kanade.tachiyomi.ui.player.OpenSubtitlesStatus
import eu.kanade.tachiyomi.ui.player.PlayerGestures
import eu.kanade.tachiyomi.ui.player.PlayerPhase
import eu.kanade.tachiyomi.ui.player.PlayerPosition
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.player.PlayerToast
import eu.kanade.tachiyomi.ui.player.SubtitleOrigin
import kotlinx.coroutines.delay
import mihon.feature.media.ui.detail.StreamGroups
import mihon.feature.titles.displayTitle
import mihon.feature.tv.LocalTvAccent
import mihon.feature.tv.TvCircleIconButton
import mihon.feature.tv.TvFilterPill
import mihon.feature.tv.TvHudActions
import mihon.feature.tv.TvHudTrack
import mihon.feature.tv.TvPalette
import mihon.feature.tv.TvPanelRow
import mihon.feature.tv.TvPillButton
import mihon.feature.tv.TvSidePanel
import mihon.feature.tv.TvType
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.FastForward
import mihon.icons.materialsymbols.rounded.Info
import mihon.icons.materialsymbols.rounded.Search
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import mihon.icons.materialsymbols.roundedfilled.SkipNext
import mihon.icons.materialsymbols.roundedfilled.SkipPrevious
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import java.util.Locale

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
            if (runCatching { defaultFocus.requestFocus() }.getOrDefault(false)) return@LaunchedEffect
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
            if (runCatching { target.requestFocus() }.getOrDefault(false)) return@LaunchedEffect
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
    var audioOpener by remember { mutableStateOf(false) }
    Box(
        modifier
            .fillMaxSize()
            .background(
                Brush.verticalGradient(
                    0f to Color.Black.copy(alpha = 0.55f),
                    0.25f to Color.Transparent,
                    0.65f to Color.Transparent,
                    1f to Color.Black.copy(alpha = 0.85f),
                ),
            ),
    ) {
        Row(
            Modifier.padding(horizontal = 64.dp, vertical = 38.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f, fill = false)) {
                val title = displayTitle(state.title, state.titleKind)
                val line = if (state.single) "" else episodeLine(state.episode)
                if (line.isNotEmpty()) {
                    Text(
                        title,
                        color = TvPalette.TextPrimary.copy(alpha = 0.8f),
                        style = TvType.Label,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Text(
                    line.ifEmpty { title },
                    color = TvPalette.TextPrimary,
                    style = TvType.Title,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (canOpenTitle) {
                TvCircleIconButton(
                    icon = MaterialSymbols.Rounded.Info,
                    contentDescription = stringResource(MR.strings.tvui_title_page),
                    modifier = Modifier
                        .focusRequester(titleFocus)
                        .focusProperties { down = playFocus }
                        .then(hideOnUp),
                    onClick = { onAction(PlayerHudAction.OpenTitle) },
                )
            }
        }
        Column(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(bottom = 34.dp)) {
            state.torrent?.let {
                Box(Modifier.padding(horizontal = 64.dp)) { TorrentChip(it, fontSize = 14.sp) }
            }
            val upTarget = aboveBar ?: titleFocus.takeIf { canOpenTitle }
            TvSeekBar(
                position = position,
                stepMs = seekMs,
                onSeekTo = { onAction(PlayerHudAction.SeekTo(it)) },
                onInteract = onInteract,
                onScrubbing = onScrubbing,
                modifier = Modifier
                    .padding(horizontal = 64.dp)
                    .focusProperties {
                        down = playFocus
                        if (upTarget != null) up = upTarget
                    }
                    .then(if (upTarget == null) hideOnUp else Modifier),
            )
            TvHudActions {
                TvCircleIconButton(
                    icon = if (state.toggleWillPause) {
                        MaterialSymbols.RoundedFilled.Pause
                    } else {
                        MaterialSymbols.RoundedFilled.PlayArrow
                    },
                    contentDescription = stringResource(
                        if (state.toggleWillPause) MR.strings.player_pause else MR.strings.player_play,
                    ),
                    size = 48.dp,
                    onClick = { onAction(PlayerHudAction.TogglePlayPause) },
                    modifier = Modifier.focusRequester(playFocus),
                )
                TvCircleIconButton(
                    icon = MaterialSymbols.Rounded.FastForward,
                    contentDescription = seekSeconds.toString(),
                    size = 48.dp,
                    modifier = Modifier.graphicsLayer { scaleX = -1f },
                    onClick = { onAction(PlayerHudAction.SeekTo((position.positionMs - seekMs).coerceAtLeast(0))) },
                )
                TvCircleIconButton(
                    icon = MaterialSymbols.Rounded.FastForward,
                    contentDescription = seekSeconds.toString(),
                    size = 48.dp,
                    onClick = { onAction(PlayerHudAction.SeekTo(position.positionMs + seekMs)) },
                )
                if (state.hasPreviousEpisode) {
                    TvCircleIconButton(
                        icon = MaterialSymbols.RoundedFilled.SkipPrevious,
                        contentDescription = stringResource(MR.strings.player_previous),
                        size = 48.dp,
                        onClick = { onAction(PlayerHudAction.PreviousEpisode) },
                    )
                }
                if (state.hasNextEpisode) {
                    TvCircleIconButton(
                        icon = MaterialSymbols.RoundedFilled.SkipNext,
                        contentDescription = stringResource(MR.strings.player_next_short),
                        size = 48.dp,
                        onClick = { onAction(PlayerHudAction.NextEpisode) },
                    )
                }
                Spacer(Modifier.weight(1f))

                @Composable
                fun SheetButton(
                    panel: PlayerSheet,
                    label: String,
                    value: String? = null,
                    description: String = label,
                    audio: Boolean = false,
                ) {
                    val restore = panel == lastSheet && (panel != PlayerSheet.AUDIO_SUBS || audio == audioOpener)
                    TvPillButton(
                        label = label,
                        subtitle = value,
                        modifier = Modifier
                            .then(if (restore) Modifier.focusRequester(sheetFocus) else Modifier)
                            .widthIn(max = 148.dp)
                            .height(48.dp)
                            .semantics { contentDescription = description },
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp),
                        onClick = {
                            audioOpener = audio
                            onAction(PlayerHudAction.OpenPanel(panel))
                        },
                    )
                }

                SheetButton(
                    PlayerSheet.AUDIO_SUBS,
                    stringResource(MR.strings.tvui_player_subtitles),
                    state.subtitles.getOrNull(state.selectedSubtitle)?.label
                        ?: stringResource(MR.strings.tvui_player_off),
                    description = stringResource(MR.strings.player_audio_subs),
                )
                SheetButton(
                    PlayerSheet.AUDIO_SUBS,
                    stringResource(MR.strings.tvui_player_audio),
                    state.audioTracks.firstOrNull { it.id == state.selectedAudio }?.label
                        ?: state.audioTracks.singleOrNull()?.label
                        ?: stringResource(MR.strings.tvui_player_auto),
                    audio = true,
                )
                if (state.qualities.size > 1) {
                    val quality = qualityLabel(state)
                    SheetButton(
                        PlayerSheet.QUALITY,
                        stringResource(MR.strings.tvui_player_quality),
                        quality,
                        description = quality,
                    )
                }
                val speed = "${formatRate(state.rate)}×"
                SheetButton(
                    PlayerSheet.SPEED,
                    stringResource(MR.strings.tvui_player_speed),
                    speed,
                    description = if (state.rate == 1f) stringResource(MR.strings.player_speed) else speed,
                )
                SheetButton(
                    PlayerSheet.SOURCES,
                    stringResource(MR.strings.tvui_player_source),
                    state.activeStream?.let(StreamGroups::provider) ?: stringResource(MR.strings.player_sources),
                    description = stringResource(MR.strings.player_sources),
                )
                if (!state.single && state.episodes.size > 1) {
                    SheetButton(PlayerSheet.EPISODES, stringResource(MR.strings.player_episodes))
                }
                SheetButton(PlayerSheet.MORE, stringResource(MR.strings.player_more))
            }
        }
    }
}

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

    Row(
        modifier
            .fillMaxWidth()
            .height(40.dp)
            .semantics {
                contentDescription = seekLabel
                progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f)
            }
            .onKeyEvent { event ->
                val step = when (event.key) {
                    Key.DirectionLeft -> -1
                    Key.DirectionRight -> 1
                    Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                        val pending = target ?: return@onKeyEvent false
                        if (event.type == KeyEventType.KeyUp) {
                            if (!event.nativeKeyEvent.isCanceled) onSeekTo(pending)
                            target = null
                            repeats = 0
                        }
                        return@onKeyEvent true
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
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val elapsed = PlayerGestures.formatTime(shown)
        val delta = shown - position.positionMs
        Text(
            text = if (target == null) {
                elapsed
            } else {
                "$elapsed  " + (if (delta >= 0) "+" else "−") + PlayerGestures.formatTime(kotlin.math.abs(delta))
            },
            style = TvType.Label,
            color = TvPalette.TextPrimary,
        )
        TvHudTrack(
            fraction = fraction,
            accent = LocalTvAccent.current,
            modifier = Modifier.weight(1f),
            focused = focused,
            buffered = buffered,
        )
        Text(
            if (duration > 0) "−" + PlayerGestures.formatTime((duration - shown).coerceAtLeast(0)) else "--:--",
            style = TvType.Label,
            color = TvPalette.TextPrimary.copy(alpha = 0.8f),
        )
    }
}

private const val COMMIT_DELAY_MS = 700L

@Composable
fun TvSubtitlesAudioPanel(
    state: PlayerState,
    actions: PlayerSheetActions,
    initialAudio: Boolean = false,
) {
    var audio by remember { mutableStateOf(initialAudio) }
    val title = displayTitle(state.title, state.titleKind)
    val episode = state.episode?.takeUnless { state.single }
    val eyebrow = if (episode == null) {
        title
    } else {
        "$title · " + stringResource(MR.strings.player_episode_short, formatNumber(episode.number))
    }
    val selected = if (audio) {
        state.audioTracks.indexOfFirst { it.id == state.selectedAudio }.coerceAtLeast(0)
    } else {
        state.selectedSubtitle.takeIf { it in state.subtitles.indices } ?: state.subtitles.size
    }
    TvSidePanel(
        title = stringResource(MR.strings.tvui_player_subtitles_audio),
        eyebrow = eyebrow,
        onDismissRequest = actions.close,
        initialFirstVisibleItemIndex = (selected - 2).coerceAtLeast(0),
        footerContent = if (!audio) {
            {
                val locale = Locale.getDefault()
                val seconds = remember(locale) {
                    val number = NumberFormat.getNumberInstance(locale).apply {
                        minimumFractionDigits = 1
                        maximumFractionDigits = 1
                    }
                    MeasureFormat.getInstance(locale, MeasureFormat.FormatWidth.NARROW, number)
                }
                val delayMs = state.subtitleDelayMs
                TvPanelRow(
                    label = stringResource(MR.strings.tvui_player_timing),
                    selected = false,
                    trailingText = (if (delayMs >= 0) "+" else "") +
                        seconds.format(Measure(delayMs / 1000.0, MeasureUnit.SECOND)),
                    modifier = Modifier.onPreviewKeyEvent { event ->
                        val step = when (event.key) {
                            Key.DirectionLeft -> -100L
                            Key.DirectionRight -> 100L
                            else -> return@onPreviewKeyEvent false
                        }
                        if (event.type == KeyEventType.KeyDown) {
                            actions.setSubtitleDelay((delayMs + step).coerceIn(-10_000L, 10_000L))
                        }
                        true
                    },
                    onClick = actions.resetSubtitleTiming,
                )
            }
        } else {
            null
        },
        footerHint = stringResource(MR.strings.tvui_player_timing_hint),
        headerExtra = {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TvFilterPill(stringResource(MR.strings.tvui_player_subtitles), !audio, { audio = false })
                TvFilterPill(stringResource(MR.strings.tvui_player_audio), audio, { audio = true })
                TvFilterPill(
                    stringResource(MR.strings.tvui_player_tab_style),
                    selected = false,
                    onClick = { actions.open(PlayerSheet.SUBTITLE_STYLE) },
                )
            }
        },
    ) { first ->
        @Composable
        fun Track(index: Int, label: String, checked: Boolean, supporting: String? = null, onClick: () -> Unit) {
            TvPanelRow(
                label = label,
                selected = checked,
                compact = true,
                modifier = if (index == selected) Modifier.focusRequester(first) else Modifier,
                leadingIcon = if (checked) MaterialSymbols.Rounded.Check else null,
                supporting = supporting,
                onClick = onClick,
            )
        }
        if (audio) {
            if (state.audioTracks.isEmpty()) {
                item {
                    Track(0, stringResource(MR.strings.player_audio_default), true) { actions.selectAudio(null) }
                }
            }
            items(state.audioTracks.size) { index ->
                val track = state.audioTracks[index]
                Track(index, track.label, track.id == state.selectedAudio) { actions.selectAudio(track.id) }
            }
        } else {
            items(state.subtitles.size) { index ->
                val track = state.subtitles[index]
                val origin = when (track.origin) {
                    SubtitleOrigin.SOURCE -> MR.strings.suggestions_from_the_source
                    SubtitleOrigin.EMBEDDED -> MR.strings.player_subtitles_embedded
                    SubtitleOrigin.CUSTOM -> MR.strings.player_subtitles_custom
                    SubtitleOrigin.OPENSUBTITLES, SubtitleOrigin.SUBTITLECAT -> MR.strings.player_subtitles_online
                }
                Track(index, track.label, index == selected, stringResource(origin)) { actions.selectSubtitle(index) }
            }
            item {
                Track(state.subtitles.size, stringResource(MR.strings.tvui_player_off), state.selectedSubtitle < 0) {
                    actions.selectSubtitle(-1)
                }
            }
            if (state.openSubtitles == OpenSubtitlesStatus.IDLE) {
                item {
                    TvPanelRow(
                        label = stringResource(MR.strings.player_search_opensubtitles),
                        selected = false,
                        leadingIcon = MaterialSymbols.Rounded.Search,
                        onClick = actions.searchOpenSubtitles,
                    )
                }
            }
        }
    }
}

@Composable
fun TvNextEpisodeOverlay(
    countdown: Int,
    episodeTitle: String,
    metadata: String,
    artwork: Any?,
    onPlayNow: () -> Unit,
    onWatchCredits: () -> Unit,
    modifier: Modifier = Modifier,
    currentTitle: String? = null,
    currentEpisode: String? = null,
) {
    val playFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        withFrameNanos {}
        playFocus.requestFocus()
    }
    BackHandler(onBack = onWatchCredits)
    Box(
        modifier.fillMaxSize().padding(64.dp),
        contentAlignment = Alignment.BottomEnd,
    ) {
        if (!currentTitle.isNullOrBlank() || !currentEpisode.isNullOrBlank()) {
            Column(Modifier.align(Alignment.TopStart), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                if (!currentTitle.isNullOrBlank()) {
                    Text(
                        currentTitle,
                        color = TvPalette.TextPrimary,
                        style = TvType.Title,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (!currentEpisode.isNullOrBlank()) {
                    Text(
                        currentEpisode,
                        color = TvPalette.TextPrimary,
                        style = TvType.Label,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                TvPillButton(
                    label = stringResource(MR.strings.tvui_player_play_now),
                    icon = MaterialSymbols.RoundedFilled.SkipNext,
                    primary = true,
                    modifier = Modifier.focusRequester(playFocus).height(50.dp),
                    onClick = onPlayNow,
                )
                TvPillButton(
                    label = stringResource(MR.strings.tvui_player_watch_credits),
                    modifier = Modifier.height(50.dp),
                    onClick = onWatchCredits,
                )
            }
            Row(
                Modifier.width(520.dp).background(TvPalette.Panel, RoundedCornerShape(16.dp)).padding(22.dp),
                horizontalArrangement = Arrangement.spacedBy(18.dp),
            ) {
                Box(
                    Modifier.width(200.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(12.dp))
                        .background(TvPalette.CardElevated),
                    contentAlignment = Alignment.Center,
                ) {
                    AsyncImage(
                        model = artwork,
                        contentDescription = null,
                        modifier = Modifier.fillMaxSize(),
                        contentScale = ContentScale.Crop,
                    )
                    Icon(MaterialSymbols.RoundedFilled.PlayArrow, null, Modifier.size(34.dp), tint = Color.White)
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        stringResource(MR.strings.tvui_player_next_in, countdown),
                        style = TvType.Label,
                        color = lerp(LocalTvAccent.current, Color.White, 0.55f),
                    )
                    Text(
                        episodeTitle,
                        style = TvType.RowHeader,
                        color = TvPalette.TextPrimary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(metadata, style = TvType.Caption, color = TvPalette.TextSecondary, maxLines = 2)
                }
            }
        }
    }
}
