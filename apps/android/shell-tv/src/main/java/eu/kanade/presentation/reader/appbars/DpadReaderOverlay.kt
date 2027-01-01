package eu.kanade.presentation.reader.appbars

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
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
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.reader.ReaderHudAction
import eu.kanade.presentation.reader.components.ChapterNavigatorType
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButton
import mihon.feature.tv.TvCircleIconButton
import mihon.feature.tv.TvHudActions
import mihon.feature.tv.TvHudTrack
import mihon.feature.tv.TvModeAccents
import mihon.feature.tv.TvPalette
import mihon.feature.tv.TvPillButton
import mihon.feature.tv.TvType
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Bookmark
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens

object DpadReaderOverlay : ReaderHudRenderer {
    @Composable
    override fun Render(state: RegularBarsState, onAction: (ReaderHudAction) -> Unit) {
        AnimatedVisibility(
            visible = state.visible,
            enter = fadeIn(tween(150)),
            exit = fadeOut(tween(150)),
        ) {
            val topActionFocus = remember { FocusRequester() }
            val scrubberFocus = remember { FocusRequester() }
            val primaryActionFocus = remember { FocusRequester() }
            val hasScrubber = state.showSlider && state.totalPages > 1
            val initialFocus = if (hasScrubber) scrubberFocus else primaryActionFocus
            LaunchedEffect(state.visible, hasScrubber) {
                if (!state.visible) return@LaunchedEffect
                repeat(3) {
                    withFrameNanos {}
                    if (initialFocus.requestFocus()) return@LaunchedEffect
                }
            }

            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0f to Color.Black.copy(alpha = 0.78f),
                            0.26f to Color.Transparent,
                            0.56f to Color.Transparent,
                            1f to Color.Black.copy(alpha = 0.90f),
                        ),
                    ),
            ) {
                val pageLabel = stringResource(MR.strings.reader_page_slider, state.currentPage, state.totalPages)
                TvReaderHeader(
                    state = state,
                    topActionFocus = topActionFocus,
                    downTarget = initialFocus,
                    onAction = onAction,
                    modifier = Modifier.align(Alignment.TopStart),
                )
                Column(
                    Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .padding(bottom = 34.dp),
                ) {
                    if (hasScrubber) {
                        TvPageScrubber(
                            state = state,
                            pageLabel = pageLabel,
                            onAction = onAction,
                            modifier = Modifier
                                .padding(horizontal = 64.dp)
                                .focusRequester(scrubberFocus)
                                .focusProperties {
                                    up = topActionFocus
                                    down = primaryActionFocus
                                },
                        )
                    }
                    TvReaderActions(
                        state = state,
                        primaryActionFocus = primaryActionFocus,
                        upTarget = if (hasScrubber) scrubberFocus else topActionFocus,
                        onAction = onAction,
                    )
                }
            }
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
        TvReaderButton(
            icon = icon,
            label = label,
            enabled = enabled,
            showLabel = showLabel,
            restColor = restColor,
            iconModifier = iconModifier,
            onClick = onClick,
        )
    }
}

@Composable
private fun TvReaderHeader(
    state: RegularBarsState,
    topActionFocus: FocusRequester,
    downTarget: FocusRequester,
    onAction: (ReaderHudAction) -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier.fillMaxWidth().padding(horizontal = 64.dp, vertical = 36.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Column(Modifier.weight(1f)) {
            val chapter = state.chapterTitle?.takeIf { it.isNotBlank() }
            if (chapter != null) {
                Text(
                    state.mangaTitle.orEmpty(),
                    color = TvPalette.TextSecondary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Text(
                chapter ?: state.mangaTitle.orEmpty(),
                color = TvPalette.TextPrimary,
                fontSize = 24.sp,
                fontWeight = FontWeight.ExtraBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            stringResource(MR.strings.tvui_reader_hint),
            color = TvPalette.TextPrimary,
            style = TvType.Caption,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 360.dp)
                .background(TvPalette.Ground.copy(alpha = 0.65f), CircleShape)
                .padding(horizontal = 12.dp, vertical = 6.dp),
        )
        Row(Modifier.tvRow(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            val headerButton = Modifier.focusProperties { down = downTarget }
            TvCircleIconButton(
                icon = if (state.bookmarked) {
                    MaterialSymbols.RoundedFilled.Bookmark
                } else {
                    MaterialSymbols.Rounded.Bookmark
                },
                contentDescription = stringResource(
                    if (state.bookmarked) MR.strings.action_remove_bookmark else MR.strings.action_bookmark,
                ),
                modifier = headerButton.focusRequester(topActionFocus),
                size = 40.dp,
                active = state.bookmarked,
                accent = TvModeAccents.Manga,
                onClick = { onAction(ReaderHudAction.ToggleBookmark) },
            )
            if (state.isHttpSource) {
                TvCircleIconButton(
                    icon = MaterialSymbols.Rounded.Public,
                    contentDescription = stringResource(MR.strings.action_open_in_web_view),
                    modifier = headerButton,
                    size = 40.dp,
                    onClick = { onAction(ReaderHudAction.ToggleWebView) },
                )
            }
        }
    }
}

@Composable
private fun TvPageScrubber(
    state: RegularBarsState,
    pageLabel: String,
    onAction: (ReaderHudAction) -> Unit,
    modifier: Modifier = Modifier,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val isRtl = state.chapterNavigatorType == ChapterNavigatorType.HORIZONTAL_RTL
    val fraction = ((state.currentPage - 1).toFloat() / (state.totalPages - 1).coerceAtLeast(1)).coerceIn(0f, 1f)
    CompositionLocalProvider(LocalLayoutDirection provides if (isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr) {
        Row(
            modifier
                .fillMaxWidth()
                .height(48.dp)
                .semantics {
                    contentDescription = pageLabel
                    progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f)
                }
                .onKeyEvent { event ->
                    val step = when (event.key) {
                        Key.DirectionLeft -> if (isRtl) 1 else -1
                        Key.DirectionRight -> if (isRtl) -1 else 1
                        Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                            if (event.type == KeyEventType.KeyUp) onAction(ReaderHudAction.FinishSeek)
                            return@onKeyEvent true
                        }
                        else -> return@onKeyEvent false
                    }
                    when (event.type) {
                        KeyEventType.KeyDown -> {
                            val next = (state.currentPage + step).coerceIn(1, state.totalPages)
                            if (next != state.currentPage) onAction(ReaderHudAction.SeekPage(next - 1))
                        }
                        KeyEventType.KeyUp -> onAction(ReaderHudAction.FinishSeek)
                    }
                    true
                }
                .focusable(interactionSource = interaction),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(
                stringResource(MR.strings.tvui_reader_page_n, state.currentPage),
                color = TvPalette.TextPrimary,
                style = TvType.Label,
            )
            TvHudTrack(
                fraction = fraction,
                accent = TvModeAccents.Manga,
                modifier = Modifier.weight(1f),
                focused = focused,
            )
            Text(
                stringResource(MR.strings.tvui_reader_of_n, state.totalPages),
                color = TvPalette.TextPrimary.copy(alpha = 0.8f),
                style = TvType.Label,
            )
        }
    }
}

@Composable
private fun TvReaderActions(
    state: RegularBarsState,
    primaryActionFocus: FocusRequester,
    upTarget: FocusRequester,
    onAction: (ReaderHudAction) -> Unit,
) {
    TvHudActions {
        val button = Modifier.focusProperties { up = upTarget }
        if (state.showChapterButtons) {
            val previous = stringResource(MR.strings.action_previous_chapter)
            val next = stringResource(MR.strings.action_next_chapter)
            TvPillButton(
                label = stringResource(MR.strings.tvui_reader_prev_chapter),
                modifier = button.width(186.dp).height(50.dp).semantics { contentDescription = previous },
                enabled = state.enabledPrevious,
                onClick = { onAction(ReaderHudAction.PreviousChapter) },
            )
            TvPillButton(
                label = stringResource(MR.strings.tvui_reader_next_chapter),
                modifier = button.width(156.dp).height(50.dp).semantics { contentDescription = next },
                enabled = state.enabledNext,
                onClick = { onAction(ReaderHudAction.NextChapter) },
            )
        }
        Spacer(Modifier.weight(1f))

        var primaryAttached = false
        fun toolModifier(): Modifier {
            if (primaryAttached) return button
            primaryAttached = true
            return button.focusRequester(primaryActionFocus)
        }

        @Composable
        fun Tool(
            modifier: Modifier,
            label: String,
            action: ReaderHudAction,
            subtitle: String? = null,
            description: String = label,
        ) {
            TvPillButton(
                label = label,
                subtitle = subtitle,
                modifier = modifier.widthIn(max = 176.dp).height(48.dp).semantics { contentDescription = description },
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp),
                onClick = { onAction(action) },
            )
        }

        @Composable
        fun toggleLabel(active: Boolean) = stringResource(if (active) MR.strings.on else MR.strings.off)

        state.barButtons.forEach { slot ->
            when (slot) {
                ReaderBarButton.READING_MODE -> Tool(
                    modifier = toolModifier(),
                    label = stringResource(MR.strings.tvui_reader_reading),
                    action = ReaderHudAction.OpenReadingMode,
                    subtitle = stringResource(state.readingMode.stringRes),
                    description = stringResource(MR.strings.viewer),
                )
                ReaderBarButton.TRANSLATE -> {
                    val translateModifier = toolModifier()
                    Box(contentAlignment = Alignment.Center) {
                        Tool(
                            modifier = translateModifier,
                            label = stringResource(MR.strings.tvui_reader_translate),
                            action = ReaderHudAction.OpenTranslate,
                            subtitle = toggleLabel(state.translated),
                            description = stringResource(MR.strings.translation_manga_translate_page),
                        )
                        state.translateTip?.invoke()
                    }
                }
                ReaderBarButton.CROP_BORDERS -> if (state.showCrop) {
                    Tool(
                        modifier = toolModifier(),
                        label = stringResource(MR.strings.tvui_reader_crop),
                        action = ReaderHudAction.ToggleCropBorders,
                        subtitle = toggleLabel(state.cropEnabled),
                        description = stringResource(MR.strings.pref_crop_borders),
                    )
                }
                ReaderBarButton.AUTO_SCROLL -> state.autoScrolling?.let { scrolling ->
                    Tool(
                        modifier = toolModifier(),
                        label = stringResource(MR.strings.auto_scroll),
                        action = ReaderHudAction.ToggleAutoScroll,
                        subtitle = toggleLabel(scrolling),
                    )
                }
                ReaderBarButton.ROTATION_LOCK, ReaderBarButton.SCREENSHOT -> Unit
            }
        }
        Tool(toolModifier(), stringResource(MR.strings.chapters), ReaderHudAction.OpenChapters)
        Tool(button, stringResource(MR.strings.action_settings), ReaderHudAction.OpenSettings)
    }
}

@Composable
private fun TvReaderButton(
    icon: ImageVector,
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    showLabel: Boolean = true,
    restColor: Color = Color.White.copy(alpha = 0.14f),
    iconModifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    val progress by animateFloatAsState(if (focused) 1f else 0f, tween(150), label = "readerBarFocus")
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            modifier = modifier
                .graphicsLayer {
                    scaleX = 1f + 0.1f * progress
                    scaleY = scaleX
                }
                .size(48.dp)
                .onFocusChanged { focused = it.isFocused }
                .clip(CircleShape)
                .background(lerp(restColor, YorinFocusTokens.FocusFill, progress))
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
                tint = lerp(Color.White, YorinFocusTokens.FocusContent, progress)
                    .copy(alpha = if (enabled) 1f else DISABLED_ALPHA),
                modifier = iconModifier.size(22.dp),
            )
        }
        if (showLabel) {
            Text(
                text = label,
                color = Color.White,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier
                    .padding(top = 6.dp)
                    // Reserve label height without letting translated text shift neighbouring buttons.
                    .layout { measurable, constraints ->
                        val placeable = measurable.measure(
                            constraints.copy(minWidth = 0, maxWidth = Constraints.Infinity),
                        )
                        val x = Alignment.CenterHorizontally.align(placeable.width, 0, layoutDirection)
                        layout(0, placeable.height) { placeable.place(x, 0) }
                    }
                    .graphicsLayer { alpha = progress }
                    .clearAndSetSemantics {},
            )
        }
    }
}

private const val DISABLED_ALPHA = 0.38f
