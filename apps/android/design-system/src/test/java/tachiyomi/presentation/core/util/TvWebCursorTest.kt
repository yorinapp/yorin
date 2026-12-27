package tachiyomi.presentation.core.util

import android.app.Activity
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewGroup
import android.webkit.WebView
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.IntSize
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowChoreographer
import org.robolectric.shadows.ShadowLooper
import java.time.Duration

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class TvWebCursorTest {
    private var leaves = 0
    private val cursor = TvWebCursor(onLeave = { leaves++ }).apply { onSize(IntSize(400, 300)) }
    private val touches = mutableListOf<Pair<Int, Offset>>()
    private val view = object : WebView(RuntimeEnvironment.getApplication()) {
        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            touches += event.action to Offset(event.x, event.y)
            return true
        }
    }

    @Before
    fun setUp() {
        ShadowChoreographer.setPaused(true)
        ShadowChoreographer.setFrameDelay(Duration.ofMillis(16))
    }

    @After
    fun tearDown() {
        cursor.stop()
    }

    @Test
    fun `D-pad moves from the center and clamps to the last pixel`() {
        assertEquals(Offset(200f, 150f), cursor.position)
        key(KeyEvent.KEYCODE_DPAD_RIGHT)
        assertTrue(cursor.position.x > 200f)
        assertEquals(150f, cursor.position.y, 0f)
        key(KeyEvent.KEYCODE_DPAD_DOWN)
        assertTrue(cursor.position.y > 150f)
        repeat(20) {
            key(KeyEvent.KEYCODE_DPAD_RIGHT, repeat = 20)
            key(KeyEvent.KEYCODE_DPAD_DOWN, repeat = 20)
        }
        assertEquals(Offset(399f, 299f), cursor.position)
        repeat(20) {
            key(KeyEvent.KEYCODE_DPAD_LEFT, repeat = 20)
            key(KeyEvent.KEYCODE_DPAD_UP, repeat = 20)
        }
        assertEquals(Offset.Zero, cursor.position)
        assertEquals(0, leaves)
    }

    @Test
    fun `center and A tap at the current position and hold a single touch until release`() {
        key(KeyEvent.KEYCODE_DPAD_RIGHT)
        val down = MotionEvent.ACTION_DOWN to cursor.position
        val up = MotionEvent.ACTION_UP to cursor.position
        for (code in listOf(KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_BUTTON_A)) {
            key(code)
            key(code, KeyEvent.ACTION_UP)
            assertEquals(listOf(down, up), touches)
            touches.clear()

            key(code)
            key(code, repeat = 1)
            key(code, repeat = 2)
            assertEquals(listOf(down), touches)
            key(code, KeyEvent.ACTION_UP)
            assertEquals(listOf(down, up), touches)
            touches.clear()
        }
    }

    @Test
    fun `menu Y and start leave only on initial press`() {
        for (code in listOf(KeyEvent.KEYCODE_MENU, KeyEvent.KEYCODE_BUTTON_Y, KeyEvent.KEYCODE_BUTTON_START)) {
            val before = leaves
            key(code)
            assertEquals(before + 1, leaves)
            key(code, repeat = 1)
            key(code, KeyEvent.ACTION_UP)
            assertEquals(before + 1, leaves)
        }
    }

    @Test
    fun `left stick ignores drift independently and scales movement`() {
        val start = cursor.position
        assertFalse(motion(MotionEvent.AXIS_X to 0.1f, MotionEvent.AXIS_Y to -0.1f))
        assertEquals(start, cursor.position)
        assertTrue(motion(MotionEvent.AXIS_X to 0.8f, MotionEvent.AXIS_Y to 0.1f))
        val step = 8f * view.resources.displayMetrics.density
        assertEquals(start + Offset(0.8f * step, 0f), cursor.position)
        assertTrue(motion(MotionEvent.AXIS_Y to -0.8f))
        assertEquals(start + Offset(0.8f * step, -0.8f * step), cursor.position)
        assertFalse(cursor.hint)
    }

    @Test
    fun `held stick stops at the top until released and pushed up again`() {
        repeat(40) { assertTrue(motion(MotionEvent.AXIS_Y to -1f)) }
        assertEquals(0f, cursor.position.y, 0f)
        assertEquals(0, leaves)
        assertFalse(motion(MotionEvent.AXIS_Y to -0.1f))
        assertTrue(motion(MotionEvent.AXIS_Y to -1f))
        assertTrue(motion(MotionEvent.AXIS_Y to -1f))
        assertEquals(1, leaves)
    }

    @Test
    fun `web view forwards hat movement ahead of conflicting stick input`() {
        val webView = TvWebView(view.context).apply {
            onMotion = { cursor.onMotion(this, it) }
        }
        val start = cursor.position
        assertTrue(
            joystick(
                MotionEvent.AXIS_HAT_X to -1f,
                MotionEvent.AXIS_HAT_Y to 1f,
                MotionEvent.AXIS_X to 1f,
                MotionEvent.AXIS_Y to -1f,
                dispatch = webView::dispatchGenericMotionEvent,
            ),
        )
        assertTrue(cursor.position.x < start.x)
        assertTrue(cursor.position.y > start.y)
    }

    @Test
    fun `continuous stick reports update direction without moving twice in one frame`() {
        val webView = attach(cursor)
        val start = cursor.position
        val step = 8f * webView.resources.displayMetrics.density
        assertTrue(joystick(MotionEvent.AXIS_X to 1f, dispatch = webView::dispatchGenericMotionEvent))
        val first = start + Offset(step, 0f)
        assertEquals(first, cursor.position)
        repeat(3) {
            assertTrue(joystick(MotionEvent.AXIS_X to 1f, dispatch = webView::dispatchGenericMotionEvent))
        }
        assertTrue(joystick(MotionEvent.AXIS_Y to 1f, dispatch = webView::dispatchGenericMotionEvent))
        assertEquals(first, cursor.position)
        advanceFrames(1)
        assertEquals(first + Offset(0f, step), cursor.position)
    }

    @Test
    fun `stationary stick and hat ramp over animation frames and stop on neutral`() {
        val webView = attach(cursor)
        cursor.onSize(IntSize(20000, 300))
        val step = 8f * webView.resources.displayMetrics.density
        for (axis in listOf(MotionEvent.AXIS_X, MotionEvent.AXIS_HAT_X)) {
            val start = cursor.position.x
            assertTrue(joystick(axis to 1f, dispatch = webView::dispatchGenericMotionEvent))
            assertEquals(start + step, cursor.position.x, 0.01f)
            advanceFrames(11)
            assertEquals(start + 12 * step, cursor.position.x, 0.01f)
            advanceFrames(1)
            assertEquals(start + 13.5f * step, cursor.position.x, 0.01f)
            advanceFrames(48)
            val ramped = cursor.position.x
            advanceFrames(1)
            assertEquals(ramped + 3 * step, cursor.position.x, 0.01f)
            assertFalse(joystick { cursor.onMotion(webView, it) })
            assertStopped(cursor)
        }
    }

    @Test
    fun `cancel focus loss and detach stop held movement immediately`() {
        val webView = attach(cursor)
        fun hold() {
            assertTrue(joystick(MotionEvent.AXIS_X to 1f, dispatch = webView::dispatchGenericMotionEvent))
            val x = cursor.position.x
            advanceFrames(2)
            assertTrue(cursor.position.x > x)
        }
        hold()
        assertFalse(joystick(action = MotionEvent.ACTION_CANCEL) { cursor.onMotion(webView, it) })
        assertStopped(cursor)
        hold()
        webView.onWindowFocusChanged(false)
        assertStopped(cursor)
        webView.onWindowFocusChanged(true)
        hold()
        (webView.parent as ViewGroup).removeView(webView)
        assertStopped(cursor)
    }

    @Test
    fun `animation reaches the top but only a fresh upward push leaves`() {
        val webView = attach(cursor)
        assertTrue(joystick(MotionEvent.AXIS_Y to -1f, dispatch = webView::dispatchGenericMotionEvent))
        advanceFrames(40)
        assertEquals(0f, cursor.position.y, 0f)
        assertEquals(0, leaves)
        assertFalse(joystick { cursor.onMotion(webView, it) })
        assertTrue(joystick(MotionEvent.AXIS_Y to -1f, dispatch = webView::dispatchGenericMotionEvent))
        advanceFrames(10)
        assertEquals(1, leaves)
    }

    @Test
    fun `handheld ignores drift keyboard back and key releases until gamepad movement`() {
        val handheld = TvWebCursor(onLeave = { leaves++ }, initiallyActive = false)
        handheld.onSize(IntSize(400, 300))
        assertFalse(handheld.active)
        assertFalse(handheld.hint)
        assertFalse(joystick(MotionEvent.AXIS_X to 0.1f) { handheld.onMotion(view, it) })
        assertFalse(handheld.onKey(view, KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DPAD_RIGHT)))
        assertFalse(handheld.onKey(view, gamepad(KeyEvent.KEYCODE_BUTTON_B)))
        assertFalse(handheld.onKey(view, gamepad(KeyEvent.KEYCODE_BACK)))
        assertFalse(handheld.onKey(view, gamepad(KeyEvent.KEYCODE_DPAD_RIGHT, KeyEvent.ACTION_UP)))
        assertFalse(handheld.active)
        assertEquals(Offset(200f, 150f), handheld.position)
        assertTrue(handheld.onKey(view, gamepad(KeyEvent.KEYCODE_DPAD_RIGHT)))
        assertTrue(handheld.active)
        assertTrue(handheld.position.x > 200f)
    }

    @Test
    fun `gamepad A activates handheld cursor and synthesized taps keep it active`() {
        val handheld = TvWebCursor(onLeave = { leaves++ }, initiallyActive = false).apply { onSize(IntSize(400, 300)) }
        val webView = attach(handheld)
        webView.onTouch = {
            touches += it.action to Offset(it.x, it.y)
            handheld.onTouch(it)
        }
        assertTrue(webView.dispatchKeyEvent(gamepad(KeyEvent.KEYCODE_BUTTON_A)))
        assertTrue(handheld.active)
        assertTrue(webView.dispatchKeyEvent(gamepad(KeyEvent.KEYCODE_BUTTON_A, KeyEvent.ACTION_UP)))
        assertEquals(listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP), touches.map { it.first })
        assertTrue(handheld.active)
    }

    @Test
    fun `stick activates handheld cursor and touchscreen down hides it and stops animation`() {
        val handheld = TvWebCursor(onLeave = { leaves++ }, initiallyActive = false).apply { onSize(IntSize(400, 300)) }
        val webView = attach(handheld)
        assertTrue(joystick(MotionEvent.AXIS_X to 1f, dispatch = webView::dispatchGenericMotionEvent))
        assertTrue(handheld.active)
        val x = handheld.position.x
        advanceFrames(2)
        assertTrue(handheld.position.x > x)
        val touch = MotionEvent.obtain(10L, 20L, MotionEvent.ACTION_DOWN, 10f, 20f, 0)
        touch.source = InputDevice.SOURCE_TOUCHSCREEN
        webView.dispatchTouchEvent(touch)
        touch.recycle()
        assertFalse(handheld.active)
        assertStopped(handheld)
    }

    @Test
    fun `leaving or stopping cancels held stick animation and in-flight touch`() {
        val webView = attach(cursor)
        webView.onTouch = { touches += it.action to Offset(it.x, it.y) }
        assertTrue(joystick(MotionEvent.AXIS_X to 1f, dispatch = webView::dispatchGenericMotionEvent))
        assertTrue(webView.dispatchKeyEvent(gamepad(KeyEvent.KEYCODE_BUTTON_A)))
        assertTrue(webView.dispatchKeyEvent(gamepad(KeyEvent.KEYCODE_BUTTON_Y)))
        assertEquals(1, leaves)
        assertStopped(cursor)
        assertEquals(listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_CANCEL), touches.map { it.first })
        touches.clear()

        assertTrue(webView.dispatchKeyEvent(gamepad(KeyEvent.KEYCODE_BUTTON_A)))
        webView.onWindowFocusChanged(false)
        assertEquals(listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_CANCEL), touches.map { it.first })
    }

    private fun attach(cursor: TvWebCursor): TvWebView {
        val controller = Robolectric.buildActivity(Activity::class.java).create().start().resume()
        val activity = controller.get()
        return TvWebView(activity).apply {
            onKey = { cursor.onKey(this, it) }
            onMotion = { cursor.onMotion(this, it) }
            onTouch = cursor::onTouch
            onStopInput = cursor::stop
            activity.setContentView(this)
            controller.visible()
            advanceFrames(2)
        }
    }

    private fun advanceFrames(count: Int) {
        repeat(count) {
            ShadowLooper.shadowMainLooper().idleFor(Duration.ofMillis(16))
        }
    }

    private fun assertStopped(cursor: TvWebCursor) {
        val position = cursor.position
        advanceFrames(10)
        assertEquals(position, cursor.position)
    }

    private fun gamepad(code: Int, action: Int = KeyEvent.ACTION_DOWN) =
        KeyEvent(10L, 20L, action, code, 0, 0, 1, 0, 0, InputDevice.SOURCE_GAMEPAD)

    private fun key(code: Int, action: Int = KeyEvent.ACTION_DOWN, repeat: Int = 0) {
        assertTrue(cursor.onKey(view, KeyEvent(10L, 20L, action, code, repeat)))
    }

    private fun motion(vararg axes: Pair<Int, Float>): Boolean = joystick(*axes) { cursor.onMotion(view, it) }
}
