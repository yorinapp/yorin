package tachiyomi.presentation.core.components

import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.AnchoredDraggableDefaults
import androidx.compose.foundation.gestures.AnchoredDraggableState
import androidx.compose.foundation.gestures.DraggableAnchors
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.anchoredDraggable
import androidx.compose.foundation.gestures.animateTo
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidthIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import tachiyomi.presentation.core.util.isTabletUi
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.isDpadInput
import kotlin.math.roundToInt

@Composable
fun AdaptiveSheet(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    enableImplicitDismiss: Boolean = true,
    tabletMaxWidth: Dp = 460.dp,
    content: @Composable () -> Unit,
) {
    val isTv = isDpadInput
    val isTabletUi = isTabletUi()

    Dialog(
        onDismissRequest = onDismissRequest,
        properties = dialogProperties,
    ) {
        if (isTv) {
            val view = LocalView.current
            SideEffect {
                (view.parent as? DialogWindowProvider)?.window?.setSoftInputMode(
                    WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN,
                )
            }
        }
        SheetContent(
            isTabletUi = isTabletUi,
            isTv = isTv,
            enableImplicitDismiss = enableImplicitDismiss,
            onDismissRequest = onDismissRequest,
            modifier = modifier,
            tabletMaxWidth = tabletMaxWidth,
        ) {
            Box(Modifier.tvFocusOnEnter()) { content() }
        }
    }
}

private val dialogProperties = DialogProperties(
    usePlatformDefaultWidth = false,
    decorFitsSystemWindows = true,
)

@Composable
private fun SheetContent(
    isTabletUi: Boolean,
    isTv: Boolean,
    enableImplicitDismiss: Boolean,
    onDismissRequest: () -> Unit,
    modifier: Modifier,
    tabletMaxWidth: Dp,
    content: @Composable () -> Unit,
) {
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    if (isTabletUi) {
        var targetAlpha by remember { mutableFloatStateOf(0f) }
        val alpha by animateFloatAsState(
            targetValue = targetAlpha,
            animationSpec = sheetAnimationSpec,
            label = "alpha",
        )
        val internalOnDismissRequest: () -> Unit = {
            scope.launch {
                targetAlpha = 0f
                onDismissRequest()
            }
        }
        Box(
            modifier = Modifier
                // Taps only on TV: a focusable scrim or sheet would take the remote's Back, which moves focus out to
                // the nearest focusable parent before it reaches the dialog.
                .focusProperties { canFocus = !isTv }
                .clickable(
                    interactionSource = null,
                    indication = null,
                    enabled = enableImplicitDismiss,
                    onClick = internalOnDismissRequest,
                )
                .fillMaxSize()
                .alpha(alpha)
                .imePadding()
                .then(if (isTv) Modifier.background(YorinFocusTokens.SidePanelScrim) else Modifier),
            // On TV the side panel of the TV pages' pickers, not a phone dialog in the middle of the screen
            contentAlignment = if (isTv) Alignment.CenterEnd else Alignment.Center,
        ) {
            Surface(
                modifier = Modifier
                    .then(
                        if (isTv) {
                            Modifier.fillMaxHeight().width(maxOf(tabletMaxWidth, YorinFocusTokens.SidePanelWidth))
                        } else {
                            Modifier.requiredWidthIn(max = tabletMaxWidth)
                        },
                    )
                    .focusProperties { canFocus = !isTv }
                    .clickable(
                        interactionSource = null,
                        indication = null,
                        onClick = {},
                    )
                    .then(if (isTv) Modifier else Modifier.systemBarsPadding().padding(vertical = 16.dp))
                    .then(modifier),
                shape = if (isTv) RectangleShape else MaterialTheme.shapes.extraLarge,
                color = if (isTv) YorinFocusTokens.SidePanelColor else MaterialTheme.colorScheme.background,
                content = {
                    BackHandler(
                        enabled = enableImplicitDismiss && remember { derivedStateOf { alpha > 0f } }.value,
                        onBack = internalOnDismissRequest,
                    )
                    if (isTv) {
                        Box(
                            Modifier.padding(vertical = YorinFocusTokens.SafeVertical)
                                .padding(end = YorinFocusTokens.SafeHorizontal - 16.dp),
                        ) { content() }
                    } else {
                        content()
                    }
                },
            )

            LaunchedEffect(Unit) {
                targetAlpha = 1f
            }
        }
    } else {
        // Anchors: 0 = full height, 2 = medium detent (tall content only), 1 = hidden.
        val anchoredDraggableState = rememberSaveable(saver = AnchoredDraggableState.Saver()) {
            AnchoredDraggableState(initialValue = 1)
        }
        var containerHeight by remember { mutableIntStateOf(0) }
        var sheetHeight by remember { mutableIntStateOf(0) }
        val updateAnchors = {
            if (containerHeight > 0) {
                val mediumTop = sheetHeight - containerHeight * MEDIUM_DETENT_FRACTION
                val hasMedium = enableImplicitDismiss &&
                    sheetHeight > containerHeight * MEDIUM_DETENT_FRACTION + with(density) { 64.dp.toPx() } &&
                    mediumTop > 0f
                anchoredDraggableState.updateAnchors(
                    DraggableAnchors {
                        0 at 0f
                        if (hasMedium) 2 at mediumTop
                        1 at containerHeight.toFloat()
                    },
                )
            }
        }
        val flingBehavior = AnchoredDraggableDefaults.flingBehavior(
            state = anchoredDraggableState,
            positionalThreshold = { _: Float -> with(density) { 56.dp.toPx() } },
            animationSpec = sheetAnimationSpec,
        )
        val internalOnDismissRequest = {
            if (anchoredDraggableState.settledValue != 1) {
                scope.launch { anchoredDraggableState.animateTo(1) }
            }
        }
        Box(
            modifier = Modifier
                .clickable(
                    interactionSource = null,
                    indication = null,
                    enabled = enableImplicitDismiss,
                    onClick = internalOnDismissRequest,
                )
                .fillMaxSize()
                .onSizeChanged {
                    containerHeight = it.height
                    updateAnchors()
                }
                // The keyboard lifts the sheet; the sheet's own max height then shrinks to what is left.
                .imePadding(),
            contentAlignment = Alignment.BottomCenter,
        ) {
            Surface(
                modifier = Modifier
                    .widthIn(max = 460.dp)
                    .clickable(
                        interactionSource = null,
                        indication = null,
                        onClick = {},
                    )
                    .then(
                        if (enableImplicitDismiss) {
                            Modifier.nestedScroll(
                                remember(anchoredDraggableState) {
                                    anchoredDraggableState.preUpPostDownNestedScrollConnection {
                                        scope.launch { anchoredDraggableState.settle(sheetAnimationSpec) }
                                    }
                                },
                            )
                        } else {
                            Modifier
                        },
                    )
                    .then(modifier)
                    .onSizeChanged {
                        sheetHeight = it.height
                        updateAnchors()
                    }
                    .offset {
                        IntOffset(
                            0,
                            anchoredDraggableState.offset
                                .takeIf { it.isFinite() }
                                ?.roundToInt()
                                ?: 0,
                        )
                    }
                    .anchoredDraggable(
                        state = anchoredDraggableState,
                        orientation = Orientation.Vertical,
                        enabled = enableImplicitDismiss,
                        flingBehavior = flingBehavior,
                    )
                    .navigationBarsPadding()
                    .statusBarsPadding(),
                // iOS sheet: rounded top corners and a grabber.
                shape = RoundedCornerShape(topStart = 22.dp, topEnd = 22.dp),
                color = MaterialTheme.colorScheme.background,
                content = {
                    BackHandler(
                        enabled = enableImplicitDismiss && anchoredDraggableState.targetValue != 1,
                        onBack = internalOnDismissRequest,
                    )
                    Column {
                        SheetGrabber()
                        content()
                    }
                },
            )

            LaunchedEffect(anchoredDraggableState) {
                scope.launch {
                    // Wait for both heights, then open at the medium detent when the content is tall.
                    snapshotFlow { containerHeight > 0 && sheetHeight > 0 }.first { it }
                    val medium = anchoredDraggableState.anchors.hasPositionFor(2)
                    anchoredDraggableState.animateTo(if (medium) 2 else 0)
                }
                snapshotFlow { anchoredDraggableState.settledValue }
                    .drop(1)
                    .filter { it == 1 }
                    .collectLatest {
                        onDismissRequest()
                    }
            }
        }
    }
}

private fun <T> AnchoredDraggableState<T>.preUpPostDownNestedScrollConnection(
    onFling: (velocity: Float) -> Unit,
) = object : NestedScrollConnection {
    override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
        val delta = available.toFloat()
        return if (delta < 0 && source == NestedScrollSource.UserInput) {
            dispatchRawDelta(delta).toOffset()
        } else {
            Offset.Zero
        }
    }

    override fun onPostScroll(
        consumed: Offset,
        available: Offset,
        source: NestedScrollSource,
    ): Offset {
        return if (source == NestedScrollSource.UserInput) {
            dispatchRawDelta(available.toFloat()).toOffset()
        } else {
            Offset.Zero
        }
    }

    override suspend fun onPreFling(available: Velocity): Velocity {
        val toFling = available.toFloat()
        return if (toFling < 0 && offset > anchors.minPosition()) {
            onFling(toFling)
            // since we go to the anchor with tween settling, consume all for the best UX
            available
        } else {
            Velocity.Zero
        }
    }

    override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity {
        onFling(available.toFloat())
        return if (targetValue != settledValue) {
            available
        } else {
            Velocity.Zero
        }
    }

    private fun Float.toOffset(): Offset = Offset(0f, this)

    @JvmName("velocityToFloat")
    private fun Velocity.toFloat() = this.y

    @JvmName("offsetToFloat")
    private fun Offset.toFloat(): Float = this.y
}

private const val MEDIUM_DETENT_FRACTION = 0.55f

private val sheetAnimationSpec = tween<Float>(durationMillis = 350)

/** The small bar at the top of an iOS sheet that hints it can be dragged down. */
@Composable
private fun SheetGrabber() {
    Box(
        modifier = Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 2.dp),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier
                .size(width = 36.dp, height = 5.dp)
                .clip(RoundedCornerShape(50))
                .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.25f))
                .clearAndSetSemantics {},
        )
    }
}
