package tachiyomi.presentation.core.util

import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class GamepadInputTest {
    private val handler = GamepadInputHandler(GamepadMaps.READER)
    private val events = mutableListOf<KeyEvent>()

    @Test
    fun `button maps match browse reader and player controls`() {
        assertEquals(
            mapOf(
                KeyEvent.KEYCODE_BUTTON_Y to KeyEvent.KEYCODE_MENU,
                KeyEvent.KEYCODE_BUTTON_START to KeyEvent.KEYCODE_MENU,
            ),
            GamepadMaps.BROWSE,
        )
        assertEquals(
            mapOf(
                KeyEvent.KEYCODE_BUTTON_L1 to KeyEvent.KEYCODE_PAGE_UP,
                KeyEvent.KEYCODE_BUTTON_R1 to KeyEvent.KEYCODE_PAGE_DOWN,
                KeyEvent.KEYCODE_BUTTON_L2 to KeyEvent.KEYCODE_CHANNEL_DOWN,
                KeyEvent.KEYCODE_BUTTON_R2 to KeyEvent.KEYCODE_CHANNEL_UP,
                KeyEvent.KEYCODE_BUTTON_X to KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                KeyEvent.KEYCODE_BUTTON_Y to KeyEvent.KEYCODE_MENU,
                KeyEvent.KEYCODE_BUTTON_START to KeyEvent.KEYCODE_MENU,
            ),
            GamepadMaps.READER,
        )
        assertEquals(
            mapOf(
                KeyEvent.KEYCODE_BUTTON_L1 to KeyEvent.KEYCODE_MEDIA_REWIND,
                KeyEvent.KEYCODE_BUTTON_R1 to KeyEvent.KEYCODE_MEDIA_FAST_FORWARD,
                KeyEvent.KEYCODE_BUTTON_L2 to KeyEvent.KEYCODE_MEDIA_PREVIOUS,
                KeyEvent.KEYCODE_BUTTON_R2 to KeyEvent.KEYCODE_MEDIA_NEXT,
                KeyEvent.KEYCODE_BUTTON_X to KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                KeyEvent.KEYCODE_BUTTON_Y to KeyEvent.KEYCODE_C,
                KeyEvent.KEYCODE_BUTTON_START to KeyEvent.KEYCODE_MENU,
            ),
            GamepadMaps.PLAYER,
        )
    }

    @Test
    fun `handler dispatches mapped gamepad keys even when the target declines them`() {
        for (table in listOf(GamepadMaps.BROWSE, GamepadMaps.READER, GamepadMaps.PLAYER)) {
            val input = GamepadInputHandler(table)
            for ((button, mapped) in table) {
                for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
                    val handled = input.dispatchKeyEvent(KeyEvent(action, button)) {
                        events += it
                        false
                    }
                    assertTrue(handled)
                    val event = events.single()
                    assertEquals(mapped, event.keyCode)
                    assertEquals(action, event.action)
                    assertTrue(event.isFromGamepad())
                    events.clear()
                }
            }
        }
    }

    @Test
    fun `browse passes through unmapped triggers including repeated downs`() {
        val browse = GamepadInputHandler(GamepadMaps.BROWSE)
        for (button in listOf(KeyEvent.KEYCODE_BUTTON_L2, KeyEvent.KEYCODE_BUTTON_R2)) {
            for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
                val key = KeyEvent(action, button)
                val handled = browse.dispatchKeyEvent(key) {
                    events += it
                    false
                }
                assertFalse(handled)
                assertSame(key, events.single())
                events.clear()
            }
        }
    }

    @Test
    fun `remapping preserves key metadata and marks keyboard reported buttons as gamepad input`() {
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            val key = KeyEvent(
                10L,
                23L,
                action,
                KeyEvent.KEYCODE_BUTTON_L1,
                3,
                KeyEvent.META_SHIFT_ON,
                4,
                12,
                KeyEvent.FLAG_FROM_SYSTEM,
                InputDevice.SOURCE_KEYBOARD,
            )
            assertTrue(key.isFromGamepad())
            val mapped = requireNotNull(key.remapGamepad(GamepadMaps.PLAYER))
            assertEquals(KeyEvent.KEYCODE_MEDIA_REWIND, mapped.keyCode)
            assertEquals(key.downTime, mapped.downTime)
            assertEquals(key.eventTime, mapped.eventTime)
            assertEquals(key.action, mapped.action)
            assertEquals(key.repeatCount, mapped.repeatCount)
            assertEquals(key.metaState, mapped.metaState)
            assertEquals(key.deviceId, mapped.deviceId)
            assertEquals(key.scanCode, mapped.scanCode)
            assertEquals(key.flags, mapped.flags)
            assertEquals(key.source or InputDevice.SOURCE_GAMEPAD, mapped.source)
            assertTrue(mapped.isFromGamepad())
        }
    }

    @Test
    fun `only mapped buttons consume unhandled keys`() {
        val key = KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_A)
        assertFalse(key.isFromGamepad())
        assertNull(key.remapGamepad(mapOf(KeyEvent.KEYCODE_A to KeyEvent.KEYCODE_MENU)))
        val handled = handler.dispatchKeyEvent(key) {
            assertSame(key, it)
            false
        }
        assertFalse(handled)
        key.source = InputDevice.SOURCE_JOYSTICK
        assertTrue(key.isFromGamepad())
        assertTrue(handler.dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BUTTON_START)) { false })
    }

    @Test
    fun `both trigger axis pairs dispatch independent gamepad keys`() {
        val pairs = listOf(
            MotionEvent.AXIS_LTRIGGER to MotionEvent.AXIS_RTRIGGER,
            MotionEvent.AXIS_BRAKE to MotionEvent.AXIS_GAS,
        )
        for ((left, right) in pairs) {
            assertTrue(motion(left to 1f, right to 1f))
            assertTrue(motion(right to 1f))
            assertTrue(motion())
            assertEquals(
                listOf(
                    KeyEvent.KEYCODE_CHANNEL_DOWN to KeyEvent.ACTION_DOWN,
                    KeyEvent.KEYCODE_CHANNEL_UP to KeyEvent.ACTION_DOWN,
                    KeyEvent.KEYCODE_CHANNEL_DOWN to KeyEvent.ACTION_UP,
                    KeyEvent.KEYCODE_CHANNEL_UP to KeyEvent.ACTION_UP,
                ),
                events.map { it.keyCode to it.action },
            )
            assertTrue(events.all { it.source == InputDevice.SOURCE_GAMEPAD })
            events.clear()
        }
    }

    @Test
    fun `batched trigger press and release dispatch in sample order`() {
        val handled = joystick(MotionEvent.AXIS_RTRIGGER to 1f) { event ->
            event.addBatch(30L, arrayOf(MotionEvent.PointerCoords()), 0)
            handler.dispatchGenericMotionEvent(event, events::add)
        }
        assertTrue(handled)
        assertEquals(listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP), events.map { it.action })
        assertEquals(listOf(20L, 30L), events.map { it.eventTime })
        assertTrue(events.all { it.keyCode == KeyEvent.KEYCODE_CHANNEL_UP && !it.isCanceled })
    }

    @Test
    fun `hysteresis keeps a partial release down until the release threshold`() {
        val values = listOf(0.50f, 0.60f, 0.40f, 0.35f, 0.25f, 0.40f, 0.60f)
        assertEquals(
            listOf(false, true, false, false, true, false, true),
            values.map { motion(MotionEvent.AXIS_LTRIGGER to it) },
        )
        assertEquals(listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP, KeyEvent.ACTION_DOWN), events.map { it.action })
    }

    @Test
    fun `cancel dispatches both releases even if the first is unhandled`() {
        val mapper = GamepadTriggerMapper()
        joystick(MotionEvent.AXIS_BRAKE to 0.55f, MotionEvent.AXIS_GAS to 0.55f) {
            mapper.onMotion(it, GamepadMaps.PLAYER, events::add)
        }
        val cancelled = joystick(action = MotionEvent.ACTION_CANCEL) { event ->
            mapper.onMotion(event, GamepadMaps.PLAYER) {
                events += it
                false
            }
        }
        assertTrue(cancelled)
        assertEquals(4, events.size)
        assertEquals(events.take(2).map { it.keyCode }, events.takeLast(2).map { it.keyCode })
        assertTrue(events.takeLast(2).all { it.action == KeyEvent.ACTION_UP && it.isCanceled })
    }

    @Test
    fun `cancel releases only this controller's axes without a held key`() {
        motion(MotionEvent.AXIS_LTRIGGER to 1f, MotionEvent.AXIS_RTRIGGER to 1f)
        motion(MotionEvent.AXIS_LTRIGGER to 1f, deviceId = 2)
        leftKey(true)
        assertTrue(motion(action = MotionEvent.ACTION_CANCEL))
        assertFalse(motion(action = MotionEvent.ACTION_CANCEL))
        assertFalse(motion(MotionEvent.AXIS_LTRIGGER to 1f, deviceId = 2))
        assertEquals(4, events.size)
        assertEquals(KeyEvent.KEYCODE_CHANNEL_UP, events.last().keyCode)
        leftKey(false)
        assertTrue(motion(deviceId = 2))
        assertEquals(listOf(1, 1, 2, 1, 1, 2), events.map { it.deviceId })
        assertTrue(events.takeLast(3).all { it.action == KeyEvent.ACTION_UP })
        assertTrue(motion(MotionEvent.AXIS_RTRIGGER to 1f))
    }

    @Test
    fun `dual axis and key reports dispatch once in all press and release orders`() {
        fun report(axis: Boolean, down: Boolean) {
            if (axis) motion(MotionEvent.AXIS_LTRIGGER to if (down) 1f else 0f) else leftKey(down)
        }
        for (axisFirst in listOf(false, true)) {
            for (axisReleasedFirst in listOf(false, true)) {
                report(axisFirst, true)
                report(!axisFirst, true)
                report(axisFirst, true)
                report(axisReleasedFirst, false)
                assertEquals(listOf(KeyEvent.ACTION_DOWN), events.map { it.action })
                report(!axisReleasedFirst, false)
                assertEquals(listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP), events.map { it.action })
                assertTrue(events.all { it.keyCode == KeyEvent.KEYCODE_CHANNEL_DOWN })
                events.clear()
            }
        }
    }

    @Test
    fun `reset after stop or focus loss clears both reports even if releases were missed`() {
        leftKey(true)
        motion(MotionEvent.AXIS_LTRIGGER to 1f)
        handler.reset()
        leftKey(true)
        handler.reset()
        assertTrue(motion(MotionEvent.AXIS_LTRIGGER to 1f))
        assertEquals(List(3) { KeyEvent.ACTION_DOWN }, events.map { it.action })
    }

    private fun leftKey(down: Boolean) {
        val action = if (down) KeyEvent.ACTION_DOWN else KeyEvent.ACTION_UP
        val key = KeyEvent(10L, 20L, action, KeyEvent.KEYCODE_BUTTON_L2, 0, 0, 1, 0)
        assertTrue(handler.dispatchKeyEvent(key, events::add))
    }

    private fun motion(
        vararg axes: Pair<Int, Float>,
        deviceId: Int = 1,
        action: Int = MotionEvent.ACTION_MOVE,
    ): Boolean = joystick(*axes, deviceId = deviceId, action = action) { event ->
        handler.dispatchGenericMotionEvent(event) { handler.dispatchKeyEvent(it, events::add) }
    }
}

internal fun joystick(
    vararg axes: Pair<Int, Float>,
    deviceId: Int = 1,
    action: Int = MotionEvent.ACTION_MOVE,
    dispatch: (MotionEvent) -> Boolean,
): Boolean {
    val coords = MotionEvent.PointerCoords()
    for ((axis, value) in axes) coords.setAxisValue(axis, value)
    val event = MotionEvent.obtain(
        10L,
        20L,
        action,
        1,
        arrayOf(MotionEvent.PointerProperties().apply { id = 0 }),
        arrayOf(coords),
        0,
        0,
        1f,
        1f,
        deviceId,
        0,
        InputDevice.SOURCE_JOYSTICK,
        0,
    )
    return try {
        dispatch(event)
    } finally {
        event.recycle()
    }
}
