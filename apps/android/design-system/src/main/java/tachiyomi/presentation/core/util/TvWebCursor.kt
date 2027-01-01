package tachiyomi.presentation.core.util

import android.content.Context
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.webkit.WebView
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.geometry.isUnspecified
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import kotlin.math.abs
import kotlin.math.min

/** A WebView that offers its keys to [onKey] before the page can turn the arrows into its own focus moves. */
class TvWebView(context: Context) : WebView(context) {
    var onKey: (KeyEvent) -> Boolean = { false }
    var onMotion: (MotionEvent) -> Boolean = { false }
    var onTouch: (MotionEvent) -> Unit = {}
    var onStopInput: () -> Unit = {}

    override fun dispatchKeyEvent(event: KeyEvent): Boolean = onKey(event) || super.dispatchKeyEvent(event)

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean =
        onMotion(event) || super.dispatchGenericMotionEvent(event)

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        onTouch(event)
        return super.dispatchTouchEvent(event)
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (!hasWindowFocus) onStopInput()
    }

    override fun onDetachedFromWindow() {
        onStopInput()
        super.onDetachedFromWindow()
    }
}

/** Shown once per app run: the first TV WebView explains the pointer. */
private var hintShown = false

/** Real touch events reach cross-origin frames such as Cloudflare's checkbox. */
@Stable
class TvWebCursor(private val onLeave: () -> Unit, private val initiallyActive: Boolean = true) {
    var active by mutableStateOf(initiallyActive)
        private set
    var position by mutableStateOf(Offset.Unspecified)
        private set
    var hint by mutableStateOf(false)
        private set
    private var size = IntSize.Zero
    private var pressedAt: Long? = null
    private var pressedView: WebView? = null
    private var dispatchingTouch = false
    private var stickHeldUp = false
    private var stickDx = 0f
    private var stickDy = 0f
    private var stickHoldFrames = 0
    private var stickView: WebView? = null
    private var stickScheduled = false
    private val stickTick = object : Runnable {
        override fun run() {
            stickScheduled = false
            val view = stickView ?: return
            stickHoldFrames++
            move(view, stickDx, stickDy, repeat = stickRepeat, freshPress = false)
            if (stickView === view) {
                stickScheduled = true
                view.postOnAnimation(this)
            }
        }
    }

    private val stickRepeat: Int
        get() = min(stickHoldFrames / STICK_RAMP_DIVISOR, STICK_MAX_REPEAT)

    init {
        if (initiallyActive && !hintShown) {
            hint = true
            hintShown = true
        }
    }

    fun onSize(size: IntSize) {
        this.size = size
        position = clamp(if (position.isUnspecified) Offset(size.width / 2f, size.height / 2f) else position)
    }

    private fun ensureSize(view: WebView) {
        if (position.isUnspecified && view.width > 0 && view.height > 0) {
            onSize(IntSize(view.width, view.height))
        }
    }

    fun onTouch(event: MotionEvent) {
        if (!initiallyActive && active && !dispatchingTouch && event.actionMasked == MotionEvent.ACTION_DOWN &&
            (event.source and InputDevice.SOURCE_TOUCHSCREEN) == InputDevice.SOURCE_TOUCHSCREEN
        ) {
            active = false
            stop()
        }
    }

    fun stop() {
        stopStick()
        stickHeldUp = false
        cancelPress()
    }

    private fun cancelPress() {
        val pressed = pressedAt ?: return
        val view = pressedView
        pressedAt = null
        pressedView = null
        if (view != null) dispatch(view, pointerEvent(pressed, MotionEvent.ACTION_CANCEL))
    }

    private fun stopStick() {
        stickDx = 0f
        stickDy = 0f
        stickHoldFrames = 0
        stickView?.removeCallbacks(stickTick)
        stickView = null
        stickScheduled = false
    }

    fun onKey(view: WebView, event: KeyEvent): Boolean {
        ensureSize(view)
        // An on-screen keyboard's own keys (its Enter, arrows over the text) belong to the field being typed in.
        if (event.flags and KeyEvent.FLAG_SOFT_KEYBOARD != 0 || position.isUnspecified) return false
        val down = event.action == KeyEvent.ACTION_DOWN
        if (!active && (!down || !event.isFromGamepad())) return false
        when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> if (down) move(view, -1f, 0f, event.repeatCount)
            KeyEvent.KEYCODE_DPAD_RIGHT -> if (down) move(view, 1f, 0f, event.repeatCount)
            KeyEvent.KEYCODE_DPAD_UP -> if (down) move(view, 0f, -1f, event.repeatCount)
            KeyEvent.KEYCODE_DPAD_DOWN -> if (down) move(view, 0f, 1f, event.repeatCount)
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER,
            KeyEvent.KEYCODE_BUTTON_A,
            -> {
                val pressed = pressedAt
                if (down && event.repeatCount == 0) {
                    val time = SystemClock.uptimeMillis()
                    pressedAt = time
                    pressedView = view
                    dispatch(view, pointerEvent(time, MotionEvent.ACTION_DOWN))
                } else if (!down && pressed != null) {
                    pressedAt = null
                    pressedView = null
                    val action = if (event.isCanceled) MotionEvent.ACTION_CANCEL else MotionEvent.ACTION_UP
                    dispatch(view, pointerEvent(pressed, action))
                }
            }
            KeyEvent.KEYCODE_MENU, KeyEvent.KEYCODE_BUTTON_Y, KeyEvent.KEYCODE_BUTTON_START,
            -> if (down && event.repeatCount == 0) {
                stop()
                onLeave()
            }
            else -> return false
        }
        active = true
        hint = false
        return true
    }

    fun onMotion(view: WebView, event: MotionEvent): Boolean {
        if (event.source and InputDevice.SOURCE_JOYSTICK != InputDevice.SOURCE_JOYSTICK) return false
        if (event.action == MotionEvent.ACTION_CANCEL) {
            stop()
            return false
        }
        ensureSize(view)
        if (event.action != MotionEvent.ACTION_MOVE || position.isUnspecified) return false
        fun direction(hat: Int, stick: Int): Float {
            val dpad = event.getAxisValue(hat)
            if (abs(dpad) > 0.5f) return dpad
            val value = event.getAxisValue(stick)
            return if (abs(value) < 0.25f) 0f else value
        }
        val dx = direction(MotionEvent.AXIS_HAT_X, MotionEvent.AXIS_X)
        val dy = direction(MotionEvent.AXIS_HAT_Y, MotionEvent.AXIS_Y)
        if (dx == 0f && dy == 0f) {
            stickHeldUp = false
            stopStick()
            return false
        }
        active = true
        val freshPress = !stickHeldUp
        stickHeldUp = dy < 0f
        hint = false
        val running = stickView === view && stickScheduled && view.isAttachedToWindow
        if (stickView !== view) {
            stickView?.removeCallbacks(stickTick)
            stickScheduled = false
            stickView = view
        }
        stickDx = dx
        stickDy = dy
        if (!running || (freshPress && dy < 0f && position.y == 0f)) {
            move(view, dx, dy, repeat = stickRepeat, freshPress = freshPress)
        }
        if (stickView === view && !stickScheduled) {
            stickScheduled = true
            view.postOnAnimation(stickTick)
        }
        return true
    }

    private fun move(view: WebView, dx: Float, dy: Float, repeat: Int, freshPress: Boolean = repeat == 0) {
        val step = STEP_DP * view.resources.displayMetrics.density * min(1f + repeat / 2f, MAX_SPEEDUP)
        val target = position + Offset(dx * step, dy * step)
        position = clamp(target)
        val over = target - position
        if (over == Offset.Zero) return
        if (over.y < 0 && !view.canScrollVertically(-1)) {
            // Holding Up to scroll back to the top stops there; a fresh press then leaves for the toolbar.
            if (freshPress) {
                stopStick()
                cancelPress()
                onLeave()
            }
            return
        }
        // A mouse wheel under the pointer, so the box it is over scrolls, not only the page.
        val config = ViewConfiguration.get(view.context)
        val wheel = pointerEvent(SystemClock.uptimeMillis(), MotionEvent.ACTION_SCROLL) {
            it.setAxisValue(MotionEvent.AXIS_HSCROLL, over.x / config.scaledHorizontalScrollFactor)
            it.setAxisValue(MotionEvent.AXIS_VSCROLL, -over.y / config.scaledVerticalScrollFactor)
        }
        view.dispatchGenericMotionEvent(wheel)
        wheel.recycle()
    }

    private fun dispatch(view: WebView, event: MotionEvent) {
        dispatchingTouch = true
        try {
            view.dispatchTouchEvent(event)
        } finally {
            dispatchingTouch = false
            event.recycle()
        }
    }

    private fun pointerEvent(
        downTime: Long,
        action: Int,
        wheel: ((MotionEvent.PointerCoords) -> Unit)? = null,
    ): MotionEvent {
        val properties = MotionEvent.PointerProperties().apply {
            toolType = if (wheel != null) MotionEvent.TOOL_TYPE_MOUSE else MotionEvent.TOOL_TYPE_FINGER
        }
        val coords = MotionEvent.PointerCoords().apply {
            x = position.x
            y = position.y
            pressure = 1f
            wheel?.invoke(this)
        }
        return MotionEvent.obtain(
            downTime,
            SystemClock.uptimeMillis(),
            action,
            1,
            arrayOf(properties),
            arrayOf(coords),
            0,
            0,
            1f,
            1f,
            0,
            0,
            if (wheel != null) InputDevice.SOURCE_MOUSE else InputDevice.SOURCE_TOUCHSCREEN,
            0,
        )
    }

    private fun clamp(offset: Offset) = Offset(
        offset.x.coerceIn(0f, (size.width - 1f).coerceAtLeast(0f)),
        offset.y.coerceIn(0f, (size.height - 1f).coerceAtLeast(0f)),
    )

    private companion object {
        const val STEP_DP = 8f
        const val MAX_SPEEDUP = 8f
        const val STICK_RAMP_DIVISOR = 12
        const val STICK_MAX_REPEAT = 4
    }
}

@Composable
fun TvWebCursorOverlay(cursor: TvWebCursor, modifier: Modifier = Modifier) {
    val accent = MaterialTheme.colorScheme.primary
    Box(
        modifier
            .onSizeChanged(cursor::onSize)
            .drawWithContent {
                drawContent()
                val at = cursor.position
                if (cursor.active && at.isSpecified) {
                    drawCircle(Color.Black.copy(alpha = 0.4f), 13.dp.toPx(), at)
                    drawCircle(Color.White, 10.dp.toPx(), at, style = Stroke(3.dp.toPx()))
                    drawCircle(accent, 4.dp.toPx(), at)
                }
            },
    ) {
        if (cursor.active && cursor.hint) {
            Surface(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 32.dp),
                shape = MaterialTheme.shapes.medium,
                color = MaterialTheme.colorScheme.inverseSurface.copy(alpha = 0.9f),
                contentColor = MaterialTheme.colorScheme.inverseOnSurface,
            ) {
                Text(
                    stringResource(MR.strings.webview_tv_hint),
                    style = MaterialTheme.typography.bodyLarge,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                )
            }
        }
    }
}
