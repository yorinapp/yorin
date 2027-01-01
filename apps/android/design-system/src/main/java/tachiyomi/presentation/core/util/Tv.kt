package tachiyomi.presentation.core.util

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.isDpadInput

fun Context.isTelevision(): Boolean {
    // Asked through the application: an activity's own UiModeManager reads the activity's display id, which on
    // Android 17 throws before the activity is attached (BaseActivity.attachBaseContext asks this that early).
    val context = applicationContext ?: this
    val uiMode = runCatching { context.getSystemService(UiModeManager::class.java)?.currentModeType }.getOrNull()
    return uiMode == Configuration.UI_MODE_TYPE_TELEVISION ||
        context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
}

/**
 * On TV, moves D-pad focus to the element this is applied to (before its `clickable`) once [enabled]. Keeps at it for
 * a moment: a window that has just opened (a dialog, a sheet) can't take focus on its first frame, and once it gets
 * window focus it hands focus to its first item.
 */
@Composable
fun tvInitialFocus(enabled: Boolean = true): Modifier {
    if (!isDpadInput) return Modifier
    val requester = remember { FocusRequester() }
    var focused by remember { mutableStateOf(false) }
    LaunchedEffect(enabled) {
        if (!enabled) return@LaunchedEffect
        var held = 0
        repeat(20) {
            if (focused) {
                if (++held == 3) return@LaunchedEffect
            } else {
                held = 0
                runCatching { requester.requestFocus() }
            }
            withFrameNanos {}
            delay(50)
        }
    }
    return Modifier
        .onFocusChanged { focused = it.isFocused }
        .focusRequester(requester)
}

/**
 * True for a moment after entering composition, longer than [tvInitialFocus] keeps retrying: a list dialog's selected
 * row takes focus only on opening, not again when it is scrolled out of view and back.
 */
@Composable
fun rememberOpening(): Boolean {
    var opening by remember { mutableStateOf(true) }
    LaunchedEffect(Unit) {
        delay(1_500)
        opening = false
    }
    return opening
}

/**
 * On TV, moves D-pad focus into this container's first focusable child as soon as it has one: for dialogs and
 * sheets, whose new window otherwise opens with nothing focused, so the remote does nothing. Retries while the
 * content is still loading. Pass a menu's `expanded` as [enabled]: its modifier is created with the anchor, so the
 * request has to rerun each time the menu opens.
 */
@Composable
fun Modifier.tvFocusOnEnter(enabled: Boolean = true): Modifier {
    if (!isDpadInput) return this
    val requester = remember { FocusRequester() }
    var focused by remember { mutableStateOf(false) }
    LaunchedEffect(enabled) {
        // Not reset on opening: a popup's window can hand focus to the first item before this starts, and requesting
        // again re-enters the group at its first item, undoing the user's first moves.
        if (!enabled) {
            focused = false
            return@LaunchedEffect
        }
        repeat(20) {
            withFrameNanos {}
            if (focused || runCatching { requester.requestFocus() }.getOrDefault(false)) return@LaunchedEffect
            delay(100)
        }
    }
    return this
        .tvFreshPress(enabled)
        .onFocusChanged { focused = it.hasFocus }
        .focusRequester(requester)
        .focusGroup()
}

/**
 * On TV, drops the rest of an OK press that began before this container appeared: holding OK long-presses a card,
 * whose menu or screen then opens with OK still down, and the release would click whatever took focus there (TV
 * Material's buttons click on any release). A press that starts inside passes, long presses included. A new [key]
 * starts over, for a container that stays composed between openings.
 */
@Composable
fun Modifier.tvFreshPress(key: Any? = Unit): Modifier {
    if (!isDpadInput) return this
    var started by remember(key) { mutableStateOf(false) }
    return onPreviewKeyEvent { event ->
        if (event.key != Key.DirectionCenter && event.key != Key.Enter && event.key != Key.NumPadEnter) {
            return@onPreviewKeyEvent false
        }
        if (event.type == KeyEventType.KeyDown && event.nativeKeyEvent.repeatCount == 0) started = true
        !started
    }
}

/**
 * On TV, Left and Right stay in this row at its ends, as on Google TV: focus search would otherwise drop to whatever
 * lies below or above and to the side. Apply before a lazy row's `focusRestorer`. The TV menu is still reached from a
 * row's start: its page sends Left there itself.
 */
@Composable
fun Modifier.tvRow(): Modifier {
    if (!isDpadInput) return this
    return focusProperties {
        onExit = {
            if (requestedFocusDirection == FocusDirection.Left || requestedFocusDirection == FocusDirection.Right) {
                cancelFocusChange()
            }
        }
    }.focusGroup()
}

/**
 * Up/Down leave a focused slider instead of changing it: a Material slider takes all four arrows, so the
 * rows below it are otherwise unreachable. Left/Right still adjust it. Apply before the slider's own modifiers.
 */
@Composable
fun Modifier.tvSliderKeys(): Modifier {
    val focusManager = LocalFocusManager.current
    return onPreviewKeyEvent { event ->
        val direction = when (event.key) {
            Key.DirectionUp -> FocusDirection.Up
            Key.DirectionDown -> FocusDirection.Down
            else -> return@onPreviewKeyEvent false
        }
        if (event.type == KeyEventType.KeyDown) focusManager.moveFocus(direction)
        true
    }
}

const val TABLET_UI_REQUIRED_SCREEN_WIDTH_DP = 720

@Composable
@ReadOnlyComposable
fun isTabletUi(): Boolean =
    isDpadInput || LocalConfiguration.current.smallestScreenWidthDp >= TABLET_UI_REQUIRED_SCREEN_WIDTH_DP

@Composable
fun adaptiveKeyboardOptions(
    keyboardType: KeyboardType = KeyboardType.Text,
    imeAction: ImeAction = ImeAction.Default,
    autoCorrectEnabled: Boolean? = null,
): KeyboardOptions = KeyboardOptions(
    keyboardType = keyboardType,
    imeAction = imeAction,
    autoCorrectEnabled = autoCorrectEnabled,
    showKeyboardOnFocus = !isDpadInput,
)

@Composable
fun rememberAdaptiveListState(dpadInitialIndex: Int): LazyListState = rememberLazyListState(
    initialFirstVisibleItemIndex = if (isDpadInput) dpadInitialIndex.coerceAtLeast(0) else 0,
)

@Composable
fun Modifier.clickableWithFocusIndication(
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null,
): Modifier = if (isDpadInput) {
    combinedClickable(onClick = onClick, onLongClick = onLongClick)
} else {
    clickableNoIndication(onClick = onClick, onLongClick = onLongClick)
}

@Composable
fun Modifier.focusRing(): Modifier {
    var focused by remember { mutableStateOf(false) }
    val target = onFocusChanged { focused = it.isFocused }
    return if (focused) {
        val color = if (isDpadInput) YorinFocusTokens.FocusRingColor else MaterialTheme.colorScheme.primary
        target.border(2.dp, color, RoundedCornerShape(10.dp))
    } else {
        target
    }
}

@Composable
fun Modifier.dpadFocusBorder(interactionSource: MutableInteractionSource): Modifier {
    if (!isDpadInput) return this
    val focused by interactionSource.collectIsFocusedAsState()
    return if (focused) border(2.dp, YorinFocusTokens.FocusRingColor, RoundedCornerShape(24.dp)) else this
}

@Composable
fun Modifier.dpadFocusScale(): Modifier {
    if (!isDpadInput) return this
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.12f else 1f, label = "focusScale")
    return onFocusChanged { focused = it.isFocused }
        .graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
}

@Composable
fun Modifier.onDpadFocusChanged(onFocused: (Boolean) -> Unit): Modifier =
    if (isDpadInput) onFocusChanged { onFocused(it.isFocused) } else this

/**
 * Back that no element takes goes straight back. Compose would first move focus out to the nearest focusable parent
 * (a sheet, a card around a button), which took a press per level of nesting before the screen or menu closed.
 */
@Composable
fun Modifier.tvBackKey(): Modifier {
    val dispatcher = LocalOnBackPressedDispatcherOwner.current?.onBackPressedDispatcher ?: return this
    var pressed by remember { mutableStateOf(false) }
    return onKeyEvent { event ->
        if (event.key != Key.Back) return@onKeyEvent false
        when (event.type) {
            KeyEventType.KeyDown -> pressed = true
            KeyEventType.KeyUp -> {
                if (pressed && !event.nativeKeyEvent.isCanceled) dispatcher.onBackPressed()
                pressed = false
            }
        }
        true
    }
}

fun Modifier.tvMenuKey(action: (() -> Unit)?): Modifier = if (action == null) {
    this
} else {
    onKeyEvent { event ->
        if ((event.key == Key.Menu || event.key == Key.ButtonY) && event.type == KeyEventType.KeyDown) {
            if (event.nativeKeyEvent.repeatCount == 0) action()
            true
        } else {
            false
        }
    }
}

/**
 * Where focus returns on a page coming back from a screen it opened: the key of the element last focused ("row/card",
 * "card:…"). Every move writes it, so it's read unobserved: observed, each press would recompose the page and its cards.
 */
class TvFocusMemory(private val saved: MutableState<String?>) {
    val requester = FocusRequester()
    private val view = BringIntoViewRequester()

    var last: String?
        get() = Snapshot.withoutReadObservation { saved.value }
        set(value) {
            saved.value = value
        }

    /** Records focus on the element [key], which takes [requester] when it is the [target]. */
    fun modifier(key: String, target: String?): Modifier = Modifier
        .onFocusChanged { if (it.hasFocus) saved.value = key }
        .then(if (key == target) Modifier.focusRequester(requester).bringIntoViewRequester(view) else Modifier)

    /** Focuses the target; false when it isn't there. */
    suspend fun restore(): Boolean {
        withFrameNanos {}
        if (!runCatching { requester.requestFocus() }.getOrDefault(false)) return false
        // The list loses its scroll while the titles load: focused, the card could sit half off the screen.
        withFrameNanos {}
        view.bringIntoView()
        return true
    }
}

@Composable
fun rememberTvFocusMemory(): TvFocusMemory {
    val saved = rememberSaveable { mutableStateOf<String?>(null) }
    return remember { TvFocusMemory(saved) }
}

/** On TV, the focus memory of the phone screen on show in the TV shell, which its rows record with [tvFocusKey]. */
val LocalTvFocusMemory = staticCompositionLocalOf<TvFocusMemory?> { null }

/** Marks an element of a phone screen shown on TV, so that Back to the screen focuses it again. */
@Composable
fun Modifier.tvFocusKey(key: String): Modifier {
    val memory = LocalTvFocusMemory.current ?: return this
    return this then memory.modifier(key, memory.last)
}

/**
 * Apply [observe] before the row's clickable (which may come in the caller's modifier), [fill] after the row's
 * own background, and wrap the content in [TvFocusedRowColors].
 */
class TvRowFocus {
    var focused by mutableStateOf(false)
        private set

    @Composable
    fun observe(): Modifier = if (isDpadInput) Modifier.onFocusChanged { focused = it.hasFocus } else Modifier

    fun fill(): Modifier = Modifier.drawBehind {
        if (focused) {
            drawRoundRect(
                YorinFocusTokens.FocusFill,
                cornerRadius = CornerRadius(YorinFocusTokens.FocusCornerRadius.toPx()),
            )
        }
    }
}

/** Dark text and icons for a focused [TvRowFocus] row; the same composition either way, so row state survives. */
@Composable
fun TvFocusedRowColors(focused: Boolean, content: @Composable () -> Unit) {
    if (!isDpadInput) {
        content()
        return
    }
    val colors = MaterialTheme.colorScheme
    MaterialTheme(
        colorScheme = if (focused) {
            colors.copy(
                onSurface = YorinFocusTokens.FocusContent,
                onSurfaceVariant = YorinFocusTokens.FocusContentVariant,
                onBackground = YorinFocusTokens.FocusContent,
            )
        } else {
            colors
        },
    ) {
        // TvRowFocus already paints a solid FocusFill background; suppress extra focus borders over the row.
        CompositionLocalProvider(
            LocalIndication provides yorin.designsystem.theme.YorinFocusIndication(fillOnly = true),
            LocalContentColor provides if (focused) YorinFocusTokens.FocusContent else LocalContentColor.current,
            content = content,
        )
    }
}
