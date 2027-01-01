package eu.kanade.presentation.reader.appbars

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.GlassTheme
import eu.kanade.presentation.components.glassPanel
import eu.kanade.presentation.reader.ReaderHudAction
import eu.kanade.presentation.reader.components.ChapterNavigator
import eu.kanade.presentation.reader.components.ChapterNavigatorType
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButton
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButtons
import eu.kanade.tachiyomi.ui.reader.setting.ReaderOrientation
import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import mihon.app.di.appGraph
import tachiyomi.presentation.core.components.material.padding

private val readerBarsSlideAnimationSpec = tween<IntOffset>(200)
private val readerBarsFadeAnimationSpec = tween<Float>(150)

data class RegularBarsState(
    val visible: Boolean,
    val mangaTitle: String?,
    val chapterTitle: String?,
    val bookmarked: Boolean,
    val isHttpSource: Boolean,
    val extraActions: List<AppBar.AppBarAction>,
    val chapterNavigatorType: ChapterNavigatorType,
    val verticalNavigatorHeight: Float,
    val enabledNext: Boolean,
    val enabledPrevious: Boolean,
    val currentPage: Int,
    val totalPages: Int,
    val readingMode: ReadingMode,
    val orientation: ReaderOrientation,
    val cropEnabled: Boolean,
    val canMakeCard: Boolean,
    val autoScrolling: Boolean?,
    val showSlider: Boolean,
    val showChapterButtons: Boolean,
    val showRotationLock: Boolean,
    val showCrop: Boolean,
    val barButtons: List<ReaderBarButton> = ReaderBarButtons.initial(showRotationLock, showCrop),
    val translated: Boolean = false,
    val translateTip: (@Composable () -> Unit)? = null,
)

@Composable
fun ReaderAppBars(state: RegularBarsState, onAction: (ReaderHudAction) -> Unit) {
    LocalContext.current.appGraph.readerHudRenderer.Render(state, onAction)
}

@Composable
private fun Navigator(
    state: RegularBarsState,
    onAction: (ReaderHudAction) -> Unit,
    modifier: Modifier = Modifier,
) {
    ChapterNavigator(
        modifier = modifier,
        type = state.chapterNavigatorType,
        onNextChapter = { onAction(ReaderHudAction.NextChapter) },
        enabledNext = state.enabledNext,
        onPreviousChapter = { onAction(ReaderHudAction.PreviousChapter) },
        enabledPrevious = state.enabledPrevious,
        currentPage = state.currentPage,
        totalPages = state.totalPages,
        onPageIndexChange = { onAction(ReaderHudAction.SeekPage(it)) },
        onPageIndexChangeFinished = { onAction(ReaderHudAction.FinishSeek) },
        showSlider = state.showSlider,
        showChapterButtons = state.showChapterButtons,
    )
}

@Composable
fun RegularReaderLayout(
    state: RegularBarsState,
    onAction: (ReaderHudAction) -> Unit,
    titleModifier: Modifier = Modifier,
    bottomBar: @Composable (Modifier) -> Unit,
) = with(state) {
    val panel = Modifier.glassPanel()
    GlassTheme {
        Column(modifier = Modifier.fillMaxHeight()) {
            AnimatedVisibility(
                visible = visible,
                enter = slideInVertically(readerBarsSlideAnimationSpec) { -it } + fadeIn(readerBarsFadeAnimationSpec),
                exit = slideOutVertically(readerBarsSlideAnimationSpec) { -it } + fadeOut(readerBarsFadeAnimationSpec),
            ) {
                ReaderTopBar(
                    modifier = Modifier
                        .statusBarsPadding()
                        .padding(horizontal = 10.dp, vertical = 6.dp)
                        .then(panel)
                        .then(titleModifier),
                    mangaTitle = mangaTitle,
                    chapterTitle = chapterTitle,
                    navigateUp = { onAction(ReaderHudAction.NavigateBack) },
                    bookmarked = bookmarked,
                    onToggleBookmarked = { onAction(ReaderHudAction.ToggleBookmark) },
                    onOpenInWebView = if (isHttpSource) ({ onAction(ReaderHudAction.ToggleWebView) }) else null,
                    onOpenInBrowser = if (isHttpSource) ({ onAction(ReaderHudAction.OpenBrowser) }) else null,
                    onShare = if (isHttpSource) ({ onAction(ReaderHudAction.ShareChapter) }) else null,
                    extraActions = extraActions,
                )
            }

            val showNavigator = showSlider || showChapterButtons
            if (!showNavigator) {
                Spacer(Modifier.weight(1f))
            } else if (!chapterNavigatorType.isHorizontal()) {
                val sliderOnLeft = chapterNavigatorType == ChapterNavigatorType.VERTICAL_LEFT
                val sideOffset: (Int) -> Int = { if (sliderOnLeft) -it else it }
                CompositionLocalProvider(
                    LocalLayoutDirection provides if (sliderOnLeft) LayoutDirection.Ltr else LayoutDirection.Rtl,
                ) {
                    Row(modifier = Modifier.weight(1f)) {
                        AnimatedVisibility(
                            visible = visible,
                            enter = slideInHorizontally(readerBarsSlideAnimationSpec) { sideOffset(it) } +
                                fadeIn(readerBarsFadeAnimationSpec),
                            exit = slideOutHorizontally(readerBarsSlideAnimationSpec) { sideOffset(it) } +
                                fadeOut(readerBarsFadeAnimationSpec),
                        ) {
                            Row {
                                Spacer(modifier = Modifier.width(MaterialTheme.padding.small))
                                Box(
                                    modifier = Modifier.fillMaxHeight(),
                                    contentAlignment = Alignment.BottomCenter,
                                ) {
                                    Navigator(state, onAction, Modifier.fillMaxHeight(verticalNavigatorHeight))
                                }
                            }
                        }
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            } else {
                Spacer(Modifier.weight(1f))
            }

            AnimatedVisibility(
                visible = visible,
                enter = slideInVertically(readerBarsSlideAnimationSpec) { it } + fadeIn(readerBarsFadeAnimationSpec),
                exit = slideOutVertically(readerBarsSlideAnimationSpec) { it } + fadeOut(readerBarsFadeAnimationSpec),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(MaterialTheme.padding.small)) {
                    if (showNavigator && chapterNavigatorType.isHorizontal()) {
                        Navigator(state, onAction)
                    }
                    bottomBar(
                        Modifier
                            .navigationBarsPadding()
                            .padding(start = 10.dp, end = 10.dp, bottom = 8.dp)
                            .fillMaxWidth()
                            .then(panel)
                            .padding(horizontal = MaterialTheme.padding.small, vertical = 4.dp),
                    )
                }
            }
        }
    }
}
