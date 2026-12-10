package eu.kanade.tachiyomi.ui.reader.viewer

import kotlin.math.abs

/**
 * Whether a tap is only the finger stopping content that was still moving (a fling or a page transition) when it
 * landed. Such a tap must do nothing else: no menu toggle and no page move.
 */
fun isTapStoppingMotion(contentWasMoving: Boolean): Boolean = contentWasMoving

/**
 * Tells when a touch has dragged further than [touchSlop] from where it landed, once per touch. The reader hides its
 * menu then.
 */
class DragSlopTracker(private val touchSlop: Int) {

    private var downX = 0f
    private var downY = 0f
    private var exceeded = true

    fun onDown(x: Float, y: Float) {
        downX = x
        downY = y
        exceeded = false
    }

    /** True the first time the touch moved beyond the slop since [onDown]. */
    fun onMove(x: Float, y: Float): Boolean {
        if (exceeded) return false
        if (abs(x - downX) > touchSlop || abs(y - downY) > touchSlop) {
            exceeded = true
            return true
        }
        return false
    }
}
