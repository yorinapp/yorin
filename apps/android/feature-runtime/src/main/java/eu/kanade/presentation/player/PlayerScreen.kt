package eu.kanade.presentation.player

import android.view.accessibility.CaptioningManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.components.GlassTheme
import eu.kanade.tachiyomi.ui.player.LoadingStatus
import eu.kanade.tachiyomi.ui.player.PlayerGestures
import eu.kanade.tachiyomi.ui.player.PlayerPhase
import eu.kanade.tachiyomi.ui.player.PlayerPreferences
import eu.kanade.tachiyomi.ui.player.PlayerViewModel
import eu.kanade.tachiyomi.ui.player.PlayingFrom
import eu.kanade.tachiyomi.ui.player.SubtitleStyle
import eu.kanade.tachiyomi.ui.player.SubtitleTranslationState
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.feature.media.core.StreamKind
import mihon.feature.media.torrent.TorrentWarningDialog
import mihon.feature.media.ui.detail.StreamGroups
import mihon.feature.media.ui.detail.rememberAddonLogos
import mihon.feature.titles.displayTitle
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.Speed
import mihon.icons.materialsymbols.rounded.Storage
import mihon.icons.materialsymbols.rounded.Subtitles
import mihon.icons.materialsymbols.rounded.Tune
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.components.YorinSheet
import yorin.designsystem.theme.LocalDeviceCapabilities
import tachiyomi.presentation.core.util.collectAsState as collectPreference

private const val AUTO_HIDE_MS = 4_000L

/** Width from which the player shows the watch page as a side panel next to the video (tablets, desktop). */
private val WIDE_MIN = 840.dp

/**
 * Shorter side a tablet has at least. Big phones are wider than [WIDE_MIN] in landscape, where the video has to fill
 * the screen instead.
 */
private val TABLET_MIN = 600.dp

/** The iOS watch page's background (white 0.06). */
private val PageBackground = Color(0xFF0F0F0F)

/** Layout state the activity also drives (keyboard "F", the fullscreen button on tablets). */
@Stable
class PlayerWindow {
    var wide by mutableStateOf(false)
    var panelHidden by mutableStateOf(false)
    internal var panel by mutableStateOf<PlayerPanelState>(PlayerPanelState.Closed)

    internal fun toggleSheet(target: PlayerSheet) {
        panel = if (panel == target) PlayerPanelState.Closed else target
    }
}

internal fun PlayerViewModel.handlePlaybackAction(action: PlayerHudAction.Playback) {
    when (action) {
        PlayerHudAction.TogglePlayPause -> togglePlay()
        is PlayerHudAction.SeekTo -> seekTo(action.positionMs)
        is PlayerHudAction.SeekBy -> seekBy(action.deltaMs)
        PlayerHudAction.NextEpisode -> next()
        PlayerHudAction.PreviousEpisode -> previous()
        PlayerHudAction.ToggleLock -> setLocked(!state.value.locked)
        PlayerHudAction.CycleResizeMode -> cycleFit()
        is PlayerHudAction.SetZoom -> setZoom(action.zoom)
        is PlayerHudAction.HoldBoost -> holdBoost(action.enabled)
        PlayerHudAction.SkipIntro -> skipCurrentSegment()
        PlayerHudAction.Retry -> retry()
        PlayerHudAction.StartOver -> startOver()
        PlayerHudAction.PlayUpNext -> playUpNext()
        PlayerHudAction.CancelUpNext -> cancelUpNext()
        PlayerHudAction.ConfirmExit -> confirmExit()
    }
}

/**
 * The player, laid out like the iOS `PlayerView`: a portrait watch page (16:9 video on top, title, quick actions and
 * episodes below) that becomes full screen video in landscape, with panels as bottom sheets in portrait and a dark
 * glass side panel in landscape. Wide screens keep the watch page beside the video.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlayerScreen(
    viewModel: PlayerViewModel,
    preferences: PlayerPreferences,
    system: PlayerSystemControls,
    landscape: Boolean,
    window: PlayerWindow,
    videoSurface: @Composable (Modifier) -> Unit,
    onBack: () -> Unit,
    onToggleFullscreen: () -> Unit,
    onEnterPip: (() -> Unit)?,
    onOpenTitle: (() -> Unit)? = null,
) {
    val state by viewModel.state.collectAsState()
    val capabilities = LocalDeviceCapabilities.current
    val sheet = window.panel as? PlayerSheet
    val onAction: (PlayerHudAction) -> Unit = { action ->
        when (action) {
            is PlayerHudAction.Playback -> viewModel.handlePlaybackAction(action)
            is PlayerHudAction.OpenPanel -> window.panel = action.panel
            PlayerHudAction.ClosePanel -> window.panel = PlayerPanelState.Closed
            PlayerHudAction.EnterPip -> onEnterPip?.invoke()
            PlayerHudAction.ToggleFullscreen -> onToggleFullscreen()
            PlayerHudAction.OpenTitle -> onOpenTitle?.invoke()
            PlayerHudAction.Back -> {
                if (window.panel == PlayerPanelState.Closed) {
                    onBack()
                } else {
                    window.panel = window.panel.back(capabilities.supportsTouchGestures)
                }
            }
        }
    }
    val subtitleFile = rememberSubtitleFilePicker(viewModel)
    val actions = remember(viewModel, subtitleFile, onEnterPip) {
        PlayerSheetActions(
            setRate = viewModel::setRate,
            selectQuality = viewModel::selectQuality,
            selectStream = { index -> viewModel.state.value.streams.getOrNull(index)?.let(viewModel::selectStream) },
            switchKind = viewModel::switchKind,
            selectAudio = viewModel::selectAudio,
            selectSubtitle = viewModel::selectSubtitle,
            setSubtitleDelay = viewModel::setSubtitleDelay,
            resetSubtitleTiming = viewModel::resetSubtitleTiming,
            searchOpenSubtitles = viewModel::searchOpenSubtitles,
            startSubtitleSync = viewModel::startSubtitleSync,
            searchSubtitleCat = viewModel::searchSubtitleCat,
            openSubtitleCatRelease = viewModel::openSubtitleCatRelease,
            setAllSubtitleLanguages = viewModel::setAllSubtitleLanguages,
            loadSubtitleFile = subtitleFile,
            translateSubtitle = if (viewModel.canTranslate) viewModel::translateSubtitle else null,
            cancelTranslation = viewModel::cancelTranslation,
            retryTranslation = viewModel::retryTranslation,
            playEpisode = viewModel::playEpisode,
            switchSource = viewModel::switchSource,
            setFit = viewModel::setFit,
            setSleepMinutes = viewModel::setSleepMinutes,
            setSleepEndOfEpisode = viewModel::setSleepEndOfEpisode,
            cancelSleepTimer = viewModel::cancelSleepTimer,
            enterPip = if (onEnterPip != null) ({ onAction(PlayerHudAction.EnterPip) }) else null,
            open = { onAction(PlayerHudAction.OpenPanel(it)) },
            close = { onAction(PlayerHudAction.ClosePanel) },
        )
    }

    BackHandler(enabled = sheet != null || state.locked) {
        if (sheet != null) onAction(PlayerHudAction.Back)
    }
    BackHandler(enabled = sheet == null && !state.locked && state.subtitleSync != null) {
        viewModel.cancelSubtitleSync()
    }

    if (state.inPip) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            VideoArea(viewModel, preferences, system, VideoMode.PIP, videoSurface, onAction)
        }
        return
    }

    val remoteKeys = Modifier.onKeyEvent { event ->
        val target = when (event.key) {
            Key.Menu -> PlayerSheet.MORE
            Key.Captions -> PlayerSheet.AUDIO_SUBS
            else -> return@onKeyEvent false
        }
        if (event.type == KeyEventType.KeyDown && event.nativeKeyEvent.repeatCount == 0) {
            window.toggleSheet(target)
        }
        true
    }
    GlassTheme {
        BoxWithConstraints(Modifier.fillMaxSize().background(Color.Black).then(remoteKeys)) {
            val wide = maxWidth >= WIDE_MIN &&
                (!capabilities.supportsTouchGestures || minOf(maxWidth, maxHeight) >= TABLET_MIN)
            LaunchedEffect(wide) { window.wide = wide }
            when {
                wide -> {
                    Row(Modifier.fillMaxSize()) {
                        Box(Modifier.weight(1f).fillMaxHeight()) {
                            VideoArea(
                                viewModel,
                                preferences,
                                system,
                                if (window.panelHidden) VideoMode.FULLSCREEN else VideoMode.WIDE,
                                videoSurface,
                                onAction,
                                canEnterPip = onEnterPip != null,
                                canOpenTitle = onOpenTitle != null,
                                sheet = sheet,
                            )
                        }
                        AnimatedVisibility(
                            visible = !window.panelHidden,
                            enter = slideInHorizontally { it } + fadeIn(),
                            exit = slideOutHorizontally { it } + fadeOut(),
                        ) {
                            Box(Modifier.width(400.dp).fillMaxHeight().background(PageBackground).statusBarsPadding()) {
                                WatchPage(viewModel, onSheet = actions.open)
                            }
                        }
                    }
                    val ctx = LocalContext.current
                    val tvOverlays = remember(ctx) { ctx.appGraph.playerTvOverlayRenderer }
                    if (sheet == PlayerSheet.AUDIO_SUBS && tvOverlays != null) {
                        tvOverlays.RenderSubtitlesAudio(state, actions)
                    } else {
                        PlayerSidePanel(sheet = sheet, onDismiss = actions.close) {
                            sheet?.let { PlayerSheetContent(it, state, preferences, actions) }
                        }
                    }
                }
                landscape -> {
                    VideoArea(
                        viewModel,
                        preferences,
                        system,
                        VideoMode.FULLSCREEN,
                        videoSurface,
                        onAction,
                        canEnterPip = onEnterPip != null,
                        canOpenTitle = onOpenTitle != null,
                        sheet = sheet,
                    )
                    val ctx = LocalContext.current
                    val tvOverlays = remember(ctx) { ctx.appGraph.playerTvOverlayRenderer }
                    if (sheet == PlayerSheet.AUDIO_SUBS && tvOverlays != null) {
                        tvOverlays.RenderSubtitlesAudio(state, actions)
                    } else {
                        PlayerSidePanel(sheet = sheet, onDismiss = actions.close) {
                            sheet?.let { PlayerSheetContent(it, state, preferences, actions) }
                        }
                    }
                }
                else -> {
                    Column(Modifier.fillMaxSize().background(PageBackground)) {
                        Box(
                            Modifier
                                .background(Color.Black)
                                .statusBarsPadding()
                                .fillMaxWidth()
                                .aspectRatio(16f / 9f),
                        ) {
                            VideoArea(
                                viewModel,
                                preferences,
                                system,
                                VideoMode.PORTRAIT,
                                videoSurface,
                                onAction,
                                canEnterPip = onEnterPip != null,
                            )
                        }
                        WatchPage(viewModel, onSheet = actions.open)
                    }
                    sheet?.let { current ->
                        YorinSheet(
                            onDismissRequest = actions.close,
                            containerColor = Color(0xFF1C1C1E),
                            contentColor = Color.White,
                            contentWindowInsets = { WindowInsets.navigationBars },
                        ) {
                            GlassTheme { PlayerSheetContent(current, state, preferences, actions) }
                        }
                    }
                }
            }
        }
    }
}

private enum class VideoMode { PORTRAIT, FULLSCREEN, WIDE, PIP }

@Composable
private fun subtitleStyle(preferences: PlayerPreferences): SubtitleStyle {
    val savedSize by preferences.subtitleSize.collectPreference()
    val weight by preferences.subtitleWeight.collectPreference()
    val color by preferences.subtitleColor.collectPreference()
    val opacity by preferences.subtitleBackgroundOpacity.collectPreference()
    val outline by preferences.subtitleOutline.collectPreference()
    val vertical by preferences.subtitleVerticalPercent.collectPreference()
    val touch = LocalDeviceCapabilities.current.supportsTouchGestures
    val context = LocalContext.current
    val size = if (!touch && !preferences.subtitleSize.isSet()) {
        val scale = remember(context) {
            context.getSystemService(CaptioningManager::class.java)?.fontScale ?: 1f
        }
        (savedSize * scale).toInt().coerceIn(50, 200)
    } else {
        savedSize
    }
    return SubtitleStyle(size, weight, color, opacity, outline, vertical)
}

@Composable
private fun VideoArea(
    viewModel: PlayerViewModel,
    preferences: PlayerPreferences,
    system: PlayerSystemControls,
    mode: VideoMode,
    videoSurface: @Composable (Modifier) -> Unit,
    onAction: (PlayerHudAction) -> Unit,
    canEnterPip: Boolean = false,
    canOpenTitle: Boolean = false,
    sheet: PlayerSheet? = null,
) {
    val sheetOpen = sheet != null
    val state by viewModel.state.collectAsState()
    val position by viewModel.position.collectAsState()
    val cues by viewModel.cues.collectAsState()
    val style = subtitleStyle(preferences)
    val notice by viewModel.notices.collectAsState(null)
    val step by preferences.doubleTapSeconds.collectPreference()
    var controlsVisible by remember { mutableStateOf(true) }
    var scrubbing by remember { mutableStateOf(false) }
    var interaction by remember { mutableIntStateOf(0) }
    val density = LocalDensity.current
    val minimal = mode == VideoMode.PIP
    val fullscreen = mode != VideoMode.PORTRAIT
    val capabilities = LocalDeviceCapabilities.current
    val touch = capabilities.supportsTouchGestures
    val pillFocus = remember { FocusRequester() }
    val startOverFocus = remember { FocusRequester() }
    val upNextFocus = remember { FocusRequester() }
    val retryFocus = remember { FocusRequester() }
    val syncFocus = remember { FocusRequester() }

    // On TV a sheet keeps the controls up, so Back from it lands on the button that opened it.
    val keepVisible = !state.isPlaying || scrubbing || state.phase == PlayerPhase.FAILED || (!touch && sheetOpen)
    LaunchedEffect(controlsVisible, keepVisible, interaction) {
        if (controlsVisible && !keepVisible) {
            delay(AUTO_HIDE_MS)
            controlsVisible = false
        }
    }
    fun dispatch(action: PlayerHudAction) {
        interaction++
        onAction(action)
    }

    val input = remember { DpadVideoInput() }
    val remote = if (!touch && !minimal) {
        input.modifier(
            state = state,
            position = position,
            controlsVisible = controlsVisible,
            stepSeconds = step,
            onShow = { controlsVisible = true },
            onInteract = { interaction++ },
            onAction = onAction,
        )
    } else {
        Modifier
    }
    Box(Modifier.fillMaxSize().background(Color.Black).clipToBounds().then(remote)) {
        BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            val (width, height) = PlayerGestures.videoSize(
                constraints.maxWidth,
                constraints.maxHeight,
                state.videoWidth,
                state.videoHeight,
                state.fit,
                state.zoom,
            )
            with(density) { videoSurface(Modifier.requiredSize(width.toDp(), height.toDp())) }
        }

        // The loading screen covers the video until the stream's first frame; another stream (a failover, a source
        // switch) or the next episode brings it back. Pausing later never does.
        var started by remember(state.episode?.id, state.activeStream?.url) { mutableStateOf(false) }
        if (state.phase == PlayerPhase.PLAYING || state.phase == PlayerPhase.PAUSED ||
            state.phase == PlayerPhase.BUFFERING || state.phase == PlayerPhase.ENDED
        ) {
            started = true
        }
        val loading = !started && !minimal && state.phase != PlayerPhase.FAILED
        // On TV the loading screen starts clean; Up or Down still brings the controls (Sources, Back).
        AnimatedVisibility(
            visible = loading,
            enter = fadeIn(tween(200)),
            exit = fadeOut(tween(420)),
        ) {
            val stream = state.activeStream
            val playingFrom = PlayingFrom.resolve(
                stream?.let(StreamGroups::provider),
                state.sourceChoices,
                rememberAddonLogos(),
            )
            PlayerLoadingScreen(
                title = displayTitle(state.title, state.titleKind),
                logoUrl = state.logoUrl,
                backdropUrl = state.artworkUrl,
                episodeLine = if (state.single) null else episodeLine(state.episode),
                source = stream?.let(StreamGroups::provider).takeIf { playingFrom == null },
                status = LoadingStatus.of(
                    phase = state.phase,
                    torrentStream = stream?.torrent != null || state.torrent != null,
                    torrent = state.torrent,
                    source = stream?.let(StreamGroups::provider),
                    bufferedAheadMs = (position.bufferedMs - position.positionMs).coerceAtLeast(0),
                ),
                tv = !touch,
                playingFrom = playingFrom,
            )
        }

        val showChrome = controlsVisible && !state.locked && !minimal && state.phase != PlayerPhase.FAILED
        val subtitleInset = when {
            minimal -> 8.dp
            // Above the title and episode lines, not over them.
            showChrome && !touch -> 260.dp
            showChrome && fullscreen -> 130.dp
            showChrome -> 52.dp
            else -> if (fullscreen) 32.dp else 12.dp
        }
        SubtitleOverlay(
            cues,
            style,
            if (fullscreen) 1f else 0.75f,
            subtitleInset,
            sideInset = if (!touch && !minimal) TvPlayerSafeHorizontal else 0.dp,
        )
        if (minimal) return@Box

        with(LocalContext.current.appGraph.playerHudRenderer) {
            Render(
                PlayerHudProps(
                    input = input,
                    state = state,
                    position = position,
                    system = system,
                    stepSeconds = step,
                    fullscreen = fullscreen,
                    controlsVisible = controlsVisible,
                    showChrome = showChrome,
                    loading = loading,
                    sheet = sheet,
                    overlayFocus = when {
                        state.deadEnd != null && state.phase == PlayerPhase.FAILED -> retryFocus
                        state.upNext?.countdown != null && !state.locked -> upNextFocus
                        state.subtitleSync != null -> syncFocus
                        else -> null
                    },
                    aboveBar = when {
                        state.skipPill != null || state.upNext?.let { it.countdown == null } == true -> pillFocus
                        state.resumePrompt != null -> startOverFocus
                        else -> null
                    },
                    canEnterPip = canEnterPip,
                    canOpenTitle = canOpenTitle,
                    onAction = ::dispatch,
                    onVisibilityChange = {
                        controlsVisible = it
                        interaction++
                    },
                    onHide = { controlsVisible = false },
                    onInteract = { interaction++ },
                    onScrubbing = { scrubbing = it },
                ),
            )
        }

        val cutout = if (fullscreen) Modifier.windowInsetsPadding(WindowInsets.displayCutout) else Modifier
        Column(
            modifier = Modifier.align(Alignment.TopCenter).padding(top = if (fullscreen) 70.dp else 50.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            PlayerToastView(state.toast, onUndo = viewModel::undoSkip, onChange = viewModel::changeSource)
            TranslationBannerHost(state.subtitleTranslation, viewModel)
            PlayerNoticeView(notice, viewModel::noticeAction, viewModel::dismissNotice)
        }

        state.subtitleSync?.let { sync ->
            SyncBanner(
                step = sync.step,
                text = sync.text,
                onTap = viewModel::subtitleSyncTap,
                onDone = viewModel::finishSubtitleSync,
                onCancel = viewModel::cancelSubtitleSync,
                nowFocus = syncFocus,
                modifier = Modifier.align(Alignment.TopCenter).then(cutout).padding(top = 56.dp),
            )
        }

        val pillBottom = if (controlsVisible && !state.locked) {
            if (!touch) {
                200.dp
            } else if (fullscreen) {
                120.dp
            } else {
                52.dp
            }
        } else {
            if (fullscreen) 28.dp else 12.dp
        }
        if (!state.locked) {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .then(cutout)
                    .padding(
                        horizontal = when {
                            !touch -> TvPlayerSafeHorizontal
                            fullscreen -> 28.dp
                            else -> 12.dp
                        },
                    )
                    .padding(bottom = pillBottom),
                verticalAlignment = Alignment.Bottom,
            ) {
                state.resumePrompt?.let {
                    ResumePill(
                        it,
                        onStartOver = { onAction(PlayerHudAction.StartOver) },
                        startOverFocus = startOverFocus,
                    )
                }
                Spacer(Modifier.weight(1f))
                val pill = state.skipPill
                val upNext = state.upNext
                when {
                    pill != null -> SkipPill(
                        pill,
                        onSkip = { onAction(PlayerHudAction.SkipIntro) },
                        modifier = Modifier.focusRequester(pillFocus),
                    )
                    upNext != null && upNext.countdown == null -> NextEpisodePill(
                        onClick = { onAction(PlayerHudAction.PlayUpNext) },
                        modifier = Modifier.focusRequester(pillFocus),
                    )
                }
            }
            val upNext = state.upNext
            val ctx = LocalContext.current
            val tvOverlays = remember(ctx) { ctx.appGraph.playerTvOverlayRenderer }
            if (tvOverlays != null && upNext?.countdown != null) {
                with(tvOverlays) {
                    RenderNextEpisode(
                        upNext = upNext,
                        state = state,
                        onPlay = { onAction(PlayerHudAction.PlayUpNext) },
                        onCancel = { onAction(PlayerHudAction.CancelUpNext) },
                        cancelFocus = upNextFocus,
                    )
                }
            } else {
                AnimatedVisibility(
                    visible = upNext?.countdown != null,
                    enter = scaleIn(initialScale = 0.92f) + fadeIn(),
                    exit = scaleOut(targetScale = 0.92f) + fadeOut(),
                    modifier = Modifier.align(Alignment.Center).padding(16.dp),
                ) {
                    if (upNext != null) {
                        UpNextCard(
                            upNext,
                            fallbackStill = state.artworkUrl,
                            onPlay = { onAction(PlayerHudAction.PlayUpNext) },
                            onCancel = { onAction(PlayerHudAction.CancelUpNext) },
                            cancelFocus = upNextFocus,
                        )
                    }
                }
            }
        }

        if (state.torrentConsent != null) {
            TorrentWarningDialog(
                onConfirm = { viewModel.answerTorrentConsent(true) },
                onDismissRequest = { viewModel.answerTorrentConsent(false) },
            )
        }

        state.deadEnd?.let { deadEnd ->
            if (state.phase == PlayerPhase.FAILED) {
                DeadEndCard(
                    deadEnd = deadEnd,
                    showSources = state.streams.size > 1,
                    onRetry = { onAction(PlayerHudAction.Retry) },
                    onPickSource = { dispatch(PlayerHudAction.OpenPanel(PlayerSheet.SOURCES)) },
                    onBack = { onAction(PlayerHudAction.Back) },
                    modifier = Modifier.align(Alignment.Center).padding(16.dp),
                    retryFocus = retryFocus,
                )
            }
        }
    }
}

/** iOS `PlayerWatchPage`: title, quick actions, the version picker and the episode list under the video. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WatchPage(viewModel: PlayerViewModel, onSheet: (PlayerSheet) -> Unit) {
    val state by viewModel.state.collectAsState()
    val panel = rememberEpisodePanelState(state.episodes, state.episode?.id)
    val listState = rememberLazyListState()
    if (!state.single) {
        // Header, actions, the Sub/Dub picker and the "Episodes" title come first.
        val before = 3 + if (state.availableKinds.size > 1) 1 else 0
        EpisodePanelScroll(panel, state.episodes, state.episode?.id, listState, before)
    }

    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().background(PageBackground),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        item(key = "header") {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    displayTitle(state.title, state.titleKind),
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    color = Color.White,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                val line = if (state.single) "" else episodeLine(state.episode)
                if (line.isNotEmpty()) Text(line, color = Color.White.copy(alpha = 0.7f), fontSize = 15.sp)
                state.activeStream?.let { stream ->
                    val kind = stream.kind.takeIf { it != StreamKind.UNKNOWN }?.let { kindTitle(it) }
                    Text(
                        text = listOfNotNull(stream.label, stream.quality, kind).joinToString(" · "),
                        color = Color.White.copy(alpha = 0.5f),
                        fontSize = 12.sp,
                    )
                }
            }
        }
        item(key = "actions") {
            // Wraps onto a second line instead of scrolling sideways, so every action stays in view.
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                ControlLabel(
                    MaterialSymbols.Rounded.Speed,
                    if (state.rate == 1f) stringResource(MR.strings.player_speed) else "${formatRate(state.rate)}×",
                    { onSheet(PlayerSheet.SPEED) },
                )
                ControlLabel(
                    MaterialSymbols.Rounded.Subtitles,
                    stringResource(MR.strings.player_audio_subs),
                    { onSheet(PlayerSheet.AUDIO_SUBS) },
                )
                ControlLabel(MaterialSymbols.Rounded.Tune, qualityLabel(state), { onSheet(PlayerSheet.QUALITY) })
                ControlLabel(
                    MaterialSymbols.Rounded.Storage,
                    stringResource(MR.strings.player_sources),
                    { onSheet(PlayerSheet.SOURCES) },
                )
                ControlLabel(
                    MaterialSymbols.Rounded.Settings,
                    stringResource(MR.strings.action_settings),
                    { onSheet(PlayerSheet.MORE) },
                )
            }
        }
        if (state.availableKinds.size > 1) {
            item(key = "kinds") {
                KindPicker(state.availableKinds, state.kind, viewModel::switchKind)
            }
        }
        if (state.single) {
            item { Spacer(Modifier.height(8.dp).windowInsetsPadding(WindowInsets.navigationBars)) }
            return@LazyColumn
        }
        item(key = "episodesTitle") {
            Text(
                text = stringResource(MR.strings.player_episodes),
                fontWeight = FontWeight.SemiBold,
                fontSize = 17.sp,
                color = Color.White,
                modifier = Modifier.padding(top = 6.dp),
            )
        }
        episodePanelItems(panel, state.episodes, state.episode?.id, state.artworkUrl) { episode ->
            if (episode.id != state.episode?.id) viewModel.playEpisode(episode)
        }
        item { Spacer(Modifier.height(8.dp).windowInsetsPadding(WindowInsets.navigationBars)) }
    }
}

@Composable
private fun kindTitle(kind: StreamKind): String = stringResource(
    when (kind) {
        StreamKind.DUB -> MR.strings.player_dub
        StreamKind.RAW -> MR.strings.player_raw
        else -> MR.strings.player_sub
    },
)

/** iOS segmented `PlayerKindPicker`: Sub · Dub · Raw. */
@Composable
fun KindPicker(kinds: List<StreamKind>, selected: StreamKind?, onSelect: (StreamKind) -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(9.dp))
            .background(Color.White.copy(alpha = 0.12f))
            .padding(2.dp),
    ) {
        kinds.forEach { kind ->
            val on = kind == selected
            Text(
                text = kindTitle(kind),
                color = Color.White,
                fontWeight = if (on) FontWeight.SemiBold else FontWeight.Medium,
                fontSize = 13.sp,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(7.dp))
                    .background(if (on) Color.White.copy(alpha = 0.3f) else Color.Transparent)
                    .clickable { onSelect(kind) }
                    .padding(vertical = 7.dp),
            )
        }
    }
}

@Composable
private fun TranslationBannerHost(translation: SubtitleTranslationState, viewModel: PlayerViewModel) {
    if (!translation.running && translation.failure == null) return
    val service = LocalContext.current.appGraph.translationService
    val last = viewModel.lastTranslationConfig ?: return
    TranslationBanner(
        translation = translation,
        currentMode = last.mode,
        readyModes = listOf("online", "device", "key").filter { service.ready(it) },
        onRetry = { viewModel.retryTranslation() },
        onTryMode = {
            viewModel.retryTranslation(service.config(mode = it, source = last.source, target = last.target))
        },
        onStop = viewModel::cancelTranslation,
    )
}
