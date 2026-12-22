package tachiyomi.presentation.core.util

import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent

/** Maps controller buttons to existing remote/keyboard keycodes so gamepads work across reader, player and lists. */
object GamepadMaps {

    val READER: Map<Int, Int> = mapOf(
        KeyEvent.KEYCODE_BUTTON_L1 to KeyEvent.KEYCODE_PAGE_UP,
        KeyEvent.KEYCODE_BUTTON_R1 to KeyEvent.KEYCODE_PAGE_DOWN,
        KeyEvent.KEYCODE_BUTTON_L2 to KeyEvent.KEYCODE_CHANNEL_DOWN,
        KeyEvent.KEYCODE_BUTTON_R2 to KeyEvent.KEYCODE_CHANNEL_UP,
        KeyEvent.KEYCODE_BUTTON_X to KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
        KeyEvent.KEYCODE_BUTTON_Y to KeyEvent.KEYCODE_MENU,
        KeyEvent.KEYCODE_BUTTON_START to KeyEvent.KEYCODE_MENU,
    )

    val PLAYER: Map<Int, Int> = mapOf(
        KeyEvent.KEYCODE_BUTTON_L1 to KeyEvent.KEYCODE_MEDIA_REWIND,
        KeyEvent.KEYCODE_BUTTON_R1 to KeyEvent.KEYCODE_MEDIA_FAST_FORWARD,
        KeyEvent.KEYCODE_BUTTON_L2 to KeyEvent.KEYCODE_MEDIA_PREVIOUS,
        KeyEvent.KEYCODE_BUTTON_R2 to KeyEvent.KEYCODE_MEDIA_NEXT,
        KeyEvent.KEYCODE_BUTTON_X to KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
        KeyEvent.KEYCODE_BUTTON_Y to KeyEvent.KEYCODE_C,
        KeyEvent.KEYCODE_BUTTON_START to KeyEvent.KEYCODE_MENU,
    )

    val BROWSE: Map<Int, Int> = mapOf(
        KeyEvent.KEYCODE_BUTTON_Y to KeyEvent.KEYCODE_MENU,
        KeyEvent.KEYCODE_BUTTON_START to KeyEvent.KEYCODE_MENU,
    )
}

fun KeyEvent.isFromGamepad(): Boolean =
    (source and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
        (source and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK ||
        KeyEvent.isGamepadButton(keyCode)

internal fun KeyEvent.remapGamepad(table: Map<Int, Int>): KeyEvent? {
    if (!KeyEvent.isGamepadButton(keyCode)) return null
    val mapped = table[keyCode] ?: return null
    return KeyEvent(
        downTime,
        eventTime,
        action,
        mapped,
        repeatCount,
        metaState,
        deviceId,
        scanCode,
        flags,
        source or InputDevice.SOURCE_GAMEPAD,
    )
}

/** A trigger reported by both a key and an axis stays down until both are released. */
private class GamepadTriggerState {
    private val axes = mutableSetOf<Pair<Int, Int>>()
    private val keys = mutableSetOf<Pair<Int, Int>>()

    fun reset() {
        axes.clear()
        keys.clear()
    }

    fun isAxisPressed(deviceId: Int, code: Int): Boolean = (deviceId to code) in axes

    fun releaseDeviceAxes(deviceId: Int): List<Int> {
        val released = mutableListOf<Int>()
        val iterator = axes.iterator()
        while (iterator.hasNext()) {
            val trigger = iterator.next()
            if (trigger.first != deviceId) continue
            iterator.remove()
            if (trigger !in keys) released += trigger.second
        }
        return released
    }

    fun changed(deviceId: Int, code: Int, down: Boolean, fromAxis: Boolean): Boolean {
        val trigger = deviceId to code
        val reports = if (fromAxis) axes else keys
        val other = if (fromAxis) keys else axes
        val changed = if (down) reports.add(trigger) else reports.remove(trigger)
        return changed && trigger !in other
    }
}

private const val PRESS_THRESHOLD = 0.55f
private const val RELEASE_THRESHOLD = 0.30f

internal class GamepadTriggerMapper {
    private val state = GamepadTriggerState()

    fun reset() = state.reset()

    fun consumeDuplicateKey(event: KeyEvent, table: Map<Int, Int>): Boolean {
        if (event.keyCode !in table) return false
        if (event.keyCode != KeyEvent.KEYCODE_BUTTON_L2 && event.keyCode != KeyEvent.KEYCODE_BUTTON_R2) return false
        if (event.action != KeyEvent.ACTION_DOWN && event.action != KeyEvent.ACTION_UP) return false
        return !state.changed(event.deviceId, event.keyCode, event.action == KeyEvent.ACTION_DOWN, fromAxis = false)
    }

    fun onMotion(event: MotionEvent, table: Map<Int, Int>, dispatch: (KeyEvent) -> Boolean): Boolean {
        if (event.source and InputDevice.SOURCE_JOYSTICK != InputDevice.SOURCE_JOYSTICK) return false
        if (event.action == MotionEvent.ACTION_CANCEL) {
            var dispatched = false
            for (code in state.releaseDeviceAxes(event.deviceId)) {
                val mapped = table[code] ?: continue
                dispatch(triggerEvent(event.eventTime, event.deviceId, false, mapped, flags = KeyEvent.FLAG_CANCELED))
                dispatched = true
            }
            return dispatched
        }
        if (event.action != MotionEvent.ACTION_MOVE) return false

        fun edge(code: Int, value: Float, time: Long): Boolean {
            val mapped = table[code] ?: return false
            val down = if (state.isAxisPressed(event.deviceId, code)) {
                value > RELEASE_THRESHOLD
            } else {
                value >= PRESS_THRESHOLD
            }
            if (!state.changed(event.deviceId, code, down, fromAxis = true)) return false
            return dispatch(triggerEvent(time, event.deviceId, down, mapped))
        }

        fun sample(time: Long, history: Int? = null): Boolean {
            fun axis(id: Int) = if (history == null) {
                event.getAxisValue(id)
            } else {
                event.getHistoricalAxisValue(id, history)
            }
            val left = maxOf(axis(MotionEvent.AXIS_LTRIGGER), axis(MotionEvent.AXIS_BRAKE))
            val right = maxOf(axis(MotionEvent.AXIS_RTRIGGER), axis(MotionEvent.AXIS_GAS))
            val leftHandled = edge(KeyEvent.KEYCODE_BUTTON_L2, left, time)
            return edge(KeyEvent.KEYCODE_BUTTON_R2, right, time) || leftHandled
        }

        var handled = false
        for (h in 0 until event.historySize) {
            if (sample(event.getHistoricalEventTime(h), h)) handled = true
        }
        return sample(event.eventTime) || handled
    }

    private fun triggerEvent(time: Long, deviceId: Int, down: Boolean, code: Int, flags: Int = 0) = KeyEvent(
        time,
        time,
        if (down) KeyEvent.ACTION_DOWN else KeyEvent.ACTION_UP,
        code,
        0,
        0,
        deviceId,
        0,
        flags,
        InputDevice.SOURCE_GAMEPAD,
    )
}

class GamepadInputHandler(private val table: Map<Int, Int>) {
    private val triggers = GamepadTriggerMapper()

    fun dispatchKeyEvent(event: KeyEvent, superDispatch: (KeyEvent) -> Boolean): Boolean {
        if (triggers.consumeDuplicateKey(event, table)) return true
        val mapped = event.remapGamepad(table) ?: return superDispatch(event)
        superDispatch(mapped)
        // Prevent Android from applying the raw button's fallback action even if the mapped key was unhandled.
        return true
    }

    fun dispatchGenericMotionEvent(event: MotionEvent, dispatchKey: (KeyEvent) -> Boolean): Boolean =
        triggers.onMotion(event, table, dispatchKey)

    fun reset() = triggers.reset()
}
