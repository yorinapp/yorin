package tachiyomi.presentation.core.components.material

import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.add
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.statusBars
import androidx.compose.material3.FabPosition
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ScaffoldDefaults
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.TopAppBarScrollBehavior
import androidx.compose.material3.contentColorFor
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.isDpadInput

val adaptiveTopBarInsets: WindowInsets
    @Composable
    get() = if (isDpadInput) WindowInsets(top = YorinFocusTokens.SafeVertical) else WindowInsets.statusBars

val adaptiveAppBarWindowInsets: WindowInsets
    @Composable
    get() = if (isDpadInput) {
        TvSafeInsets.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)
    } else {
        TopAppBarDefaults.windowInsets
    }

@Composable
fun Scaffold(
    modifier: Modifier = Modifier,
    topBarScrollBehavior: TopAppBarScrollBehavior = TopAppBarDefaults.pinnedScrollBehavior(
        rememberTopAppBarState(),
    ),
    topBar: @Composable (TopAppBarScrollBehavior) -> Unit = {},
    bottomBar: @Composable () -> Unit = {},
    snackbarHost: @Composable () -> Unit = {},
    floatingActionButton: @Composable () -> Unit = {},
    floatingActionButtonPosition: FabPosition = FabPosition.End,
    containerColor: Color = MaterialTheme.colorScheme.background,
    contentColor: Color = contentColorFor(containerColor),
    // Only by default: the app's root, which also holds the TV shell, passes its own.
    contentWindowInsets: WindowInsets = if (isDpadInput) {
        ScaffoldDefaults.contentWindowInsets.add(TvSafeInsets)
    } else {
        ScaffoldDefaults.contentWindowInsets
    },
    content: @Composable (PaddingValues) -> Unit,
) {
    var fabHeight by remember { mutableIntStateOf(0) }
    val density = LocalDensity.current
    val isTv = isDpadInput
    val focusManager = LocalFocusManager.current
    val body = remember { FocusRequester() }

    androidx.compose.material3.Scaffold(
        modifier = modifier.nestedScroll(topBarScrollBehavior.nestedScrollConnection),
        topBar = {
            if (isTv) {
                // The content runs under the bar, so Down from the bar's buttons can find nothing: go into the content.
                Box(
                    Modifier.onKeyEvent { event ->
                        if (event.key != Key.DirectionDown || event.type != KeyEventType.KeyDown) {
                            return@onKeyEvent false
                        }
                        focusManager.moveFocus(FocusDirection.Down) || body.requestFocus()
                    },
                ) {
                    topBar(topBarScrollBehavior)
                }
            } else {
                topBar(topBarScrollBehavior)
            }
        },
        bottomBar = bottomBar,
        snackbarHost = snackbarHost,
        floatingActionButton = {
            Box(Modifier.onSizeChanged { fabHeight = it.height }) {
                floatingActionButton()
            }
        },
        floatingActionButtonPosition = floatingActionButtonPosition,
        containerColor = containerColor,
        contentColor = contentColor,
        contentWindowInsets = contentWindowInsets.add(WindowInsets(bottom = LocalFloatingBarInset.current)),
    ) { contentPadding ->
        val paddingValues = remember(contentPadding) {
            FabAwarePaddingValues(contentPadding) {
                if (fabHeight == 0) 0.dp else with(density) { fabHeight.toDp() } + FabSpacing
            }
        }
        if (isTv) {
            Box(Modifier.focusRequester(body).focusGroup()) { content(paddingValues) }
        } else {
            content(paddingValues)
        }
    }
}

/** True inside a TV shell page, right of its side menu: phone screens there need no safe margin at the start. */
val LocalTvSideMenu = staticCompositionLocalOf { false }

/**
 * The overscan margins phone screens keep their bars and content inside on TV, where the system bars take none. None
 * at the start beside the TV shell's side menu.
 */
val TvSafeInsets: WindowInsets
    @Composable
    @ReadOnlyComposable
    get() = WindowInsets(top = YorinFocusTokens.SafeVertical, bottom = YorinFocusTokens.SafeVertical)
        .add(
            WindowInsets(left = YorinFocusTokens.SafeHorizontal, right = YorinFocusTokens.SafeHorizontal).only(
                if (LocalTvSideMenu.current) WindowInsetsSides.End else WindowInsetsSides.Horizontal,
            ),
        )

/**
 * Height the floating tab bar covers at the bottom of a tab's screen, so lists scroll under it and end
 * above it, and FABs and snackbars sit above it.
 */
val LocalFloatingBarInset = compositionLocalOf { 0.dp }

private class FabAwarePaddingValues(
    private val base: PaddingValues,
    private val extraBottom: () -> Dp,
) : PaddingValues {
    override fun calculateLeftPadding(layoutDirection: LayoutDirection): Dp =
        base.calculateLeftPadding(layoutDirection)

    override fun calculateTopPadding(): Dp = base.calculateTopPadding()

    override fun calculateRightPadding(layoutDirection: LayoutDirection): Dp =
        base.calculateRightPadding(layoutDirection)

    override fun calculateBottomPadding(): Dp = base.calculateBottomPadding() + extraBottom()
}
private val FabSpacing = 16.dp
