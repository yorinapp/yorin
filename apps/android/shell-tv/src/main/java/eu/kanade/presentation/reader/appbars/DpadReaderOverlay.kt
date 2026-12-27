package eu.kanade.presentation.reader.appbars

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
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
import mihon.feature.tv.TvAccents
import mihon.icons.custommaterialsymbols.CustomMaterialSymbols
import mihon.icons.custommaterialsymbols.rounded.CropOff
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Bookmark
import mihon.icons.materialsymbols.rounded.Crop
import mihon.icons.materialsymbols.rounded.FormatListNumbered
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.Translate
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import mihon.icons.materialsymbols.roundedfilled.SkipNext
import mihon.icons.materialsymbols.roundedfilled.SkipPrevious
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
                    pageLabel = pageLabel,
                    topActionFocus = topActionFocus,
                    downTarget = initialFocus,
                    onAction = onAction,
                    modifier = Modifier.align(Alignment.TopStart),
                )
                Column(
                    Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .padding(
                            start = YorinFocusTokens.SafeHorizontal,
                            end = YorinFocusTokens.SafeHorizontal,
                            bottom = YorinFocusTokens.SafeVertical,
                        ),
                ) {
                    if (hasScrubber) {
                        TvPageScrubber(
                            state = state,
                            pageLabel = pageLabel,
                            onAction = onAction,
                            modifier = Modifier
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
    pageLabel: String,
    topActionFocus: FocusRequester,
    downTarget: FocusRequester,
    onAction: (ReaderHudAction) -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier
            .fillMaxWidth()
            .padding(horizontal = YorinFocusTokens.SafeHorizontal, vertical = YorinFocusTokens.SafeVertical),
    ) {
        Column(Modifier.weight(1f).padding(end = 24.dp)) {
            Text(
                state.mangaTitle.orEmpty(),
                color = Color.White,
                fontSize = 24.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            state.chapterTitle?.takeIf { it.isNotBlank() }?.let {
                Text(
                    it,
                    color = Color.White.copy(alpha = 0.76f),
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 3.dp),
                )
            }
        }
        Row(
            modifier = Modifier.tvRow(),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (state.totalPages > 0) {
                Text(
                    pageLabel,
                    color = Color.White,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    modifier = Modifier
                        .align(Alignment.Top)
                        .padding(top = 5.dp)
                        .background(Color.White.copy(alpha = 0.14f), RoundedCornerShape(50))
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                )
            }
            val headerButton = Modifier.focusProperties { down = downTarget }
            TvReaderButton(
                icon = if (state.bookmarked) {
                    MaterialSymbols.RoundedFilled.Bookmark
                } else {
                    MaterialSymbols.Rounded.Bookmark
                },
                label = stringResource(
                    if (state.bookmarked) MR.strings.action_remove_bookmark else MR.strings.action_bookmark,
                ),
                modifier = headerButton.focusRequester(topActionFocus),
                active = state.bookmarked,
                labelAlignment = if (state.isHttpSource) Alignment.CenterHorizontally else Alignment.End,
                onClick = { onAction(ReaderHudAction.ToggleBookmark) },
            )
            if (state.isHttpSource) {
                TvReaderButton(
                    icon = MaterialSymbols.Rounded.Public,
                    label = stringResource(MR.strings.action_open_in_web_view),
                    modifier = headerButton,
                    labelAlignment = Alignment.End,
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
        Column(
            modifier
                .fillMaxWidth()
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
        ) {
            BoxWithConstraints(
                Modifier.fillMaxWidth().height(34.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(if (focused) 8.dp else 5.dp)
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.24f)),
                ) {
                    Box(Modifier.fillMaxHeight().fillMaxWidth(fraction).background(Color.White))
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
                    state.currentPage.toString(),
                    color = if (focused) YorinFocusTokens.FocusContent else Color.White,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier
                        .background(
                            if (focused) YorinFocusTokens.FocusFill else Color.Transparent,
                            RoundedCornerShape(6.dp),
                        )
                        .padding(horizontal = if (focused) 8.dp else 0.dp, vertical = 2.dp),
                )
                Spacer(Modifier.weight(1f))
                Text(
                    state.totalPages.toString(),
                    color = Color.White.copy(alpha = 0.72f),
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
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
    Row(
        Modifier.fillMaxWidth().tvRow().padding(top = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val button = Modifier.focusProperties { up = upTarget }
        if (state.showChapterButtons) {
            TvReaderButton(
                icon = MaterialSymbols.RoundedFilled.SkipPrevious,
                label = stringResource(MR.strings.action_previous_chapter),
                modifier = button,
                enabled = state.enabledPrevious,
                labelAlignment = Alignment.Start,
                onClick = { onAction(ReaderHudAction.PreviousChapter) },
            )
            TvReaderButton(
                icon = MaterialSymbols.RoundedFilled.SkipNext,
                label = stringResource(MR.strings.action_next_chapter),
                modifier = button,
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

        state.barButtons.forEach { slot ->
            when (slot) {
                ReaderBarButton.READING_MODE -> TvReaderButton(
                    icon = state.readingMode.icon,
                    label = stringResource(MR.strings.viewer),
                    modifier = toolModifier(),
                    onClick = { onAction(ReaderHudAction.OpenReadingMode) },
                )
                ReaderBarButton.TRANSLATE -> {
                    val translateModifier = toolModifier()
                    Box(contentAlignment = Alignment.Center) {
                        TvReaderButton(
                            icon = MaterialSymbols.Rounded.Translate,
                            label = stringResource(MR.strings.translation_manga_translate_page),
                            modifier = translateModifier,
                            active = state.translated,
                            onClick = { onAction(ReaderHudAction.OpenTranslate) },
                        )
                        state.translateTip?.invoke()
                    }
                }
                ReaderBarButton.CROP_BORDERS -> if (state.showCrop) {
                    TvReaderButton(
                        icon = if (state.cropEnabled) {
                            MaterialSymbols.Rounded.Crop
                        } else {
                            CustomMaterialSymbols.Rounded.CropOff
                        },
                        label = stringResource(MR.strings.pref_crop_borders),
                        modifier = toolModifier(),
                        active = state.cropEnabled,
                        onClick = { onAction(ReaderHudAction.ToggleCropBorders) },
                    )
                }
                ReaderBarButton.AUTO_SCROLL -> state.autoScrolling?.let { scrolling ->
                    TvReaderButton(
                        icon = if (scrolling) {
                            MaterialSymbols.RoundedFilled.Pause
                        } else {
                            MaterialSymbols.RoundedFilled.PlayArrow
                        },
                        label = stringResource(MR.strings.auto_scroll),
                        modifier = toolModifier(),
                        active = scrolling,
                        onClick = { onAction(ReaderHudAction.ToggleAutoScroll) },
                    )
                }
                ReaderBarButton.ROTATION_LOCK, ReaderBarButton.SCREENSHOT -> Unit
            }
        }
        TvReaderButton(
            icon = MaterialSymbols.Rounded.FormatListNumbered,
            label = stringResource(MR.strings.chapters),
            modifier = toolModifier(),
            onClick = { onAction(ReaderHudAction.OpenChapters) },
        )
        TvReaderButton(
            icon = MaterialSymbols.Rounded.Settings,
            label = stringResource(MR.strings.action_settings),
            modifier = button,
            labelAlignment = Alignment.End,
            onClick = { onAction(ReaderHudAction.OpenSettings) },
        )
    }
}

@Composable
private fun TvReaderButton(
    icon: ImageVector,
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    active: Boolean = false,
    showLabel: Boolean = true,
    labelAlignment: Alignment.Horizontal = Alignment.CenterHorizontally,
    restColor: Color = Color.White.copy(alpha = 0.14f),
    iconModifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    val progress by animateFloatAsState(if (focused) 1f else 0f, tween(150), label = "readerBarFocus")
    val restBg = if (active) TvAccents.Manga.copy(alpha = 0.28f) else restColor
    val border = if (active && progress < 1f) {
        val stroke = BorderStroke(1.5.dp, TvAccents.Manga.copy(alpha = 0.8f * (1f - progress)))
        Modifier.border(stroke, CircleShape)
    } else {
        Modifier
    }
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
                .background(lerp(restBg, YorinFocusTokens.FocusFill, progress))
                .then(border)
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
                    .align(labelAlignment)
                    .padding(top = 6.dp)
                    // Reserve label height without letting translated text shift neighbouring buttons.
                    .layout { measurable, constraints ->
                        val placeable = measurable.measure(
                            constraints.copy(minWidth = 0, maxWidth = Constraints.Infinity),
                        )
                        val x = labelAlignment.align(placeable.width, 0, layoutDirection)
                        layout(0, placeable.height) { placeable.place(x, 0) }
                    }
                    .graphicsLayer { alpha = progress }
                    .clearAndSetSemantics {},
            )
        }
    }
}

private const val DISABLED_ALPHA = 0.38f
