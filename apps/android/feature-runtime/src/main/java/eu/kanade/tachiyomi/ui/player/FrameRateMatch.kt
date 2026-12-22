package eu.kanade.tachiyomi.ui.player

import kotlin.math.abs
import kotlin.math.roundToInt

/** A display mode's physical size and refresh rate, as `Display.Mode` gives them. */
data class DisplayModeSpec(val id: Int, val width: Int, val height: Int, val refreshRate: Float)

/** "Match frame rate": the display mode that shows every video frame for the same time, so a film doesn't judder. */
object FrameRateMatch {

    /**
     * A mode at [current]'s resolution whose refresh rate is a whole multiple of [frameRate]: [current] itself when it
     * is one (no needless switch, which blanks the screen), else the exact rate, else the lowest multiple. Null for an
     * unknown rate or when the display has no such mode.
     */
    fun pick(current: DisplayModeSpec, modes: List<DisplayModeSpec>, frameRate: Float): DisplayModeSpec? {
        if (frameRate.isNaN() || frameRate <= 0f) return null
        fun multiple(mode: DisplayModeSpec): Int? {
            val times = (mode.refreshRate / frameRate).roundToInt()
            return times.takeIf { it >= 1 && abs(mode.refreshRate / it - frameRate) <= TOLERANCE }
        }
        if (multiple(current) != null) return current
        return modes
            .filter { it.width == current.width && it.height == current.height }
            .mapNotNull { mode -> multiple(mode)?.let { mode to it } }
            .minByOrNull { (_, times) -> times }
            ?.first
    }

    /** Frames per second: tells 23.976 from 24 and 59.94 from 60. */
    private const val TOLERANCE = 0.01f
}
