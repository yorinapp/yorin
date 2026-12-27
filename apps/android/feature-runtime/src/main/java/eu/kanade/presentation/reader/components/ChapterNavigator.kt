package eu.kanade.presentation.reader.components

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonColors
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalSlider
import androidx.compose.material3.rememberSliderState
import androidx.compose.material3.surfaceColorAtElevation
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.reader.appbars.ReaderBarButton
import eu.kanade.presentation.theme.TachiyomiPreviewTheme
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.SkipNext
import mihon.icons.materialsymbols.rounded.SkipPrevious
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.dpadFocusBorder
import tachiyomi.presentation.core.util.isTabletUi
import tachiyomi.presentation.core.util.tvInitialFocus
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.components.YorinSlider
import yorin.designsystem.theme.LocalDeviceCapabilities
import kotlin.math.roundToInt

enum class ChapterNavigatorType {
    HORIZONTAL_LTR,
    HORIZONTAL_RTL,
    VERTICAL_LEFT,
    VERTICAL_RIGHT,
    ;

    fun isHorizontal() = this in setOf(HORIZONTAL_LTR, HORIZONTAL_RTL)
}

@Composable
fun ChapterNavigator(
    type: ChapterNavigatorType,
    onNextChapter: () -> Unit,
    enabledNext: Boolean,
    onPreviousChapter: () -> Unit,
    enabledPrevious: Boolean,
    currentPage: Int,
    totalPages: Int,
    onPageIndexChange: (Int) -> Unit,
    onPageIndexChangeFinished: () -> Unit,
    modifier: Modifier = Modifier,
    showSlider: Boolean = true,
    showChapterButtons: Boolean = true,
) {
    val haptic = LocalHapticFeedback.current

    val sliderVisible = showSlider && totalPages > 1
    val state = if (sliderVisible && !type.isHorizontal()) {
        key(totalPages) {
            rememberSliderState(
                value = currentPage.toFloat(),
                steps = totalPages - 2,
                trackRange = 1f..totalPages.toFloat(),
            )
        }
            .also {
                it.value = currentPage.toFloat()
            }
    } else {
        null
    }

    val interactionSource = remember { MutableInteractionSource() }
    val sliderDragged by interactionSource.collectIsDraggedAsState()
    LaunchedEffect(currentPage) {
        if (sliderDragged) {
            haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        }
    }

    val isTabletUi = isTabletUi()
    val mainAxisPadding = if (isTabletUi) 24.dp else 8.dp

    // Match with toolbar background color set in ReaderActivity
    val backgroundColor = MaterialTheme.colorScheme
        .surfaceColorAtElevation(3.dp)
        .copy(alpha = if (isSystemInDarkTheme()) 0.9f else 0.95f)
    val buttonColor = IconButtonDefaults.filledIconButtonColors(
        containerColor = backgroundColor,
        disabledContainerColor = backgroundColor,
    )

    val onPageChange: (Int) -> Unit = { onPageIndexChange(it - 1) }

    if (type.isHorizontal()) {
        HorizontalChapterNavigator(
            isRtl = type == ChapterNavigatorType.HORIZONTAL_RTL,
            showSlider = sliderVisible,
            onNextChapter = onNextChapter,
            enabledNext = enabledNext,
            onPreviousChapter = onPreviousChapter,
            enabledPrevious = enabledPrevious,
            currentPage = currentPage,
            totalPages = totalPages,
            onPageChange = onPageChange,
            onPageChangeFinished = onPageIndexChangeFinished,
            onPageStep = { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) },
            mainAxisPadding = mainAxisPadding,
            backgroundColor = backgroundColor,
            buttonColor = buttonColor,
            showChapterButtons = showChapterButtons,
            modifier = modifier,
        )
    } else {
        VerticalChapterNavigator(
            state = state,
            onNextChapter = onNextChapter,
            enabledNext = enabledNext,
            onPreviousChapter = onPreviousChapter,
            enabledPrevious = enabledPrevious,
            currentPage = currentPage,
            totalPages = totalPages,
            onPageChange = onPageChange,
            onPageChangeFinished = onPageIndexChangeFinished,
            interactionSource = interactionSource,
            mainAxisPadding = mainAxisPadding,
            backgroundColor = backgroundColor,
            buttonColor = buttonColor,
            showChapterButtons = showChapterButtons,
            modifier = modifier,
        )
    }
}

@Composable
fun HorizontalChapterNavigator(
    isRtl: Boolean,
    showSlider: Boolean,
    onNextChapter: () -> Unit,
    enabledNext: Boolean,
    onPreviousChapter: () -> Unit,
    enabledPrevious: Boolean,
    currentPage: Int,
    totalPages: Int,
    onPageChange: (Int) -> Unit,
    onPageChangeFinished: () -> Unit,
    onPageStep: () -> Unit,
    mainAxisPadding: Dp,
    backgroundColor: Color,
    buttonColor: IconButtonColors,
    modifier: Modifier = Modifier,
    showChapterButtons: Boolean = true,
) {
    val layoutDirection = if (isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    // We explicitly handle direction based on the reader viewer rather than the system direction
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = mainAxisPadding)
                .tvRow(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (showChapterButtons) {
                ChapterButton(
                    enabled = if (isRtl) enabledNext else enabledPrevious,
                    onClick = if (isRtl) onNextChapter else onPreviousChapter,
                    icon = MaterialSymbols.Rounded.SkipPrevious,
                    description = stringResource(
                        if (isRtl) MR.strings.action_next_chapter else MR.strings.action_previous_chapter,
                    ),
                    colors = buttonColor,
                )
            }

            if (showSlider) {
                CompositionLocalProvider(LocalLayoutDirection provides layoutDirection) {
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(24.dp))
                            .background(backgroundColor)
                            .padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(contentAlignment = Alignment.CenterEnd) {
                            Text(text = currentPage.toString())
                            // Taking up full length so the slider doesn't shift when 'currentPage' length changes
                            Text(text = totalPages.toString(), color = Color.Transparent)
                        }

                        YorinSlider(
                            value = currentPage.toFloat(),
                            valueRange = 1f..totalPages.toFloat(),
                            steps = totalPages - 2,
                            modifier = Modifier
                                .tvPageSliderKeys(
                                    vertical = false,
                                    isRtl = isRtl,
                                    currentPage = currentPage,
                                    totalPages = totalPages,
                                    onPageChange = onPageChange,
                                    onPageChangeFinished = onPageChangeFinished,
                                )
                                .then(tvInitialFocus())
                                .weight(1f)
                                .padding(horizontal = 8.dp),
                            onValueChange = {
                                val page = it.roundToInt()
                                if (page != currentPage) onPageStep()
                                onPageChange(page)
                            },
                            onValueChangeFinished = onPageChangeFinished,
                        )

                        Text(text = totalPages.toString())
                    }
                }
            } else {
                Spacer(Modifier.weight(1f))
            }

            if (showChapterButtons) {
                ChapterButton(
                    enabled = if (isRtl) enabledPrevious else enabledNext,
                    onClick = if (isRtl) onPreviousChapter else onNextChapter,
                    icon = MaterialSymbols.Rounded.SkipNext,
                    description = stringResource(
                        if (isRtl) MR.strings.action_previous_chapter else MR.strings.action_next_chapter,
                    ),
                    colors = buttonColor,
                )
            }
        }
    }
}

@Composable
fun VerticalChapterNavigator(
    state: SliderState?,
    onNextChapter: () -> Unit,
    enabledNext: Boolean,
    onPreviousChapter: () -> Unit,
    enabledPrevious: Boolean,
    currentPage: Int,
    totalPages: Int,
    onPageChange: (Int) -> Unit,
    onPageChangeFinished: () -> Unit,
    interactionSource: MutableInteractionSource,
    mainAxisPadding: Dp,
    backgroundColor: Color,
    buttonColor: IconButtonColors,
    modifier: Modifier = Modifier,
    showChapterButtons: Boolean = true,
) {
    Column(
        modifier = modifier
            .fillMaxHeight()
            .padding(vertical = mainAxisPadding),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (showChapterButtons) {
            ChapterButton(
                enabled = enabledPrevious,
                onClick = onPreviousChapter,
                icon = MaterialSymbols.Rounded.SkipPrevious,
                description = stringResource(MR.strings.action_previous_chapter),
                colors = buttonColor,
                iconModifier = Modifier.rotate(90f),
            )
        }

        if (state != null) {
            Column(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(24.dp))
                    .background(backgroundColor)
                    .dpadFocusBorder(interactionSource)
                    .padding(vertical = 16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(text = currentPage.toString())

                VerticalSlider(
                    state = state,
                    modifier = Modifier
                        .tvPageSliderKeys(
                            vertical = true,
                            isRtl = false,
                            currentPage = currentPage,
                            totalPages = totalPages,
                            onPageChange = onPageChange,
                            onPageChangeFinished = onPageChangeFinished,
                        )
                        .then(tvInitialFocus())
                        .weight(1f)
                        .padding(vertical = 8.dp),
                    onValueChange = { onPageChange(it.roundToInt()) },
                    onValueChangeFinished = onPageChangeFinished,
                    interactionSource = interactionSource,
                )

                Text(text = totalPages.toString())
            }
        } else {
            Spacer(Modifier.weight(1f))
        }

        if (showChapterButtons) {
            ChapterButton(
                enabled = enabledNext,
                onClick = onNextChapter,
                icon = MaterialSymbols.Rounded.SkipNext,
                description = stringResource(MR.strings.action_next_chapter),
                colors = buttonColor,
                iconModifier = Modifier.rotate(90f),
            )
        }
    }
}

/** On TV the reader bar's round button, so the whole reader menu focuses alike. */
@Composable
private fun ChapterButton(
    enabled: Boolean,
    onClick: () -> Unit,
    icon: ImageVector,
    description: String,
    colors: IconButtonColors,
    iconModifier: Modifier = Modifier,
) {
    if (LocalDeviceCapabilities.current.isDpad) {
        ReaderBarButton(
            icon = icon,
            label = description,
            onClick = onClick,
            enabled = enabled,
            showLabel = false,
            restColor = colors.containerColor,
            iconModifier = iconModifier,
        )
        return
    }
    FilledIconButton(enabled = enabled, onClick = onClick, colors = colors) {
        Icon(imageVector = icon, contentDescription = description, modifier = iconModifier)
    }
}

/**
 * On TV the page slider's arrows: along it they step the 1 based page and past either end move focus on, to the
 * chapter buttons; across it they leave it. The slider's own keys take every arrow, so the remote can't get out.
 */
@Composable
private fun Modifier.tvPageSliderKeys(
    vertical: Boolean,
    isRtl: Boolean,
    currentPage: Int,
    totalPages: Int,
    onPageChange: (Int) -> Unit,
    onPageChangeFinished: () -> Unit,
): Modifier {
    if (LocalDeviceCapabilities.current.supportsTouchGestures) return this
    val focusManager = LocalFocusManager.current
    val forward = when {
        vertical -> Key.DirectionDown
        isRtl -> Key.DirectionLeft
        else -> Key.DirectionRight
    }
    val backward = when {
        vertical -> Key.DirectionUp
        isRtl -> Key.DirectionRight
        else -> Key.DirectionLeft
    }
    return onPreviewKeyEvent { event ->
        val direction = when (event.key) {
            Key.DirectionUp -> FocusDirection.Up
            Key.DirectionDown -> FocusDirection.Down
            Key.DirectionLeft -> FocusDirection.Left
            Key.DirectionRight -> FocusDirection.Right
            else -> return@onPreviewKeyEvent false
        }
        val page = when (event.key) {
            forward -> currentPage + 1
            backward -> currentPage - 1
            else -> null
        }
        when {
            event.type != KeyEventType.KeyDown -> if (page != null) onPageChangeFinished()
            page != null && page in 1..totalPages -> onPageChange(page)
            // A held arrow stops at the end: leaving takes a fresh press.
            event.nativeKeyEvent.repeatCount == 0 -> focusManager.moveFocus(direction)
        }
        true
    }
}

@Preview
@Composable
private fun ChapterNavigatorPreview() {
    var currentPage by remember { mutableIntStateOf(1) }
    TachiyomiPreviewTheme {
        ChapterNavigator(
            type = ChapterNavigatorType.VERTICAL_RIGHT,
            onNextChapter = {},
            enabledNext = true,
            onPreviousChapter = {},
            enabledPrevious = true,
            currentPage = currentPage,
            totalPages = 10,
            onPageIndexChange = { currentPage = (it + 1) },
            onPageIndexChangeFinished = {},
        )
    }
}
