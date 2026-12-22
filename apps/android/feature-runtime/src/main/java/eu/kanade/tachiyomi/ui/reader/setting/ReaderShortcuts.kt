package eu.kanade.tachiyomi.ui.reader.setting

import kotlin.math.abs
import kotlin.math.roundToInt

/** How the reader's controls are laid out. */
enum class ReaderStyle { REGULAR, MINIMAL }

/** Something the Minimal style's shortcuts button can do. */
enum class ReaderShortcut {
    NONE,
    STYLED_SCREENSHOT,
    LONG_SCREENSHOT,
    BOOKMARK_PAGE,
    AUTO_SCROLL,
    SAVE_PAGE,
    SHARE_PAGE,
    CHAPTERS,
    READING_MODE,
    SLEEP_TIMER,
    NEXT_CHAPTER,
    PREVIOUS_CHAPTER,
    CROP_BORDERS,
}

enum class ShortcutGesture { LONG_PRESS, DOUBLE_TAP, SWIPE_RIGHT, SWIPE_LEFT }

data class ShortcutAssignments(
    val longPress: ReaderShortcut,
    val doubleTap: ReaderShortcut,
    val swipeRight: ReaderShortcut,
    val swipeLeft: ReaderShortcut,
) {
    fun actionFor(gesture: ShortcutGesture): ReaderShortcut = when (gesture) {
        ShortcutGesture.LONG_PRESS -> longPress
        ShortcutGesture.DOUBLE_TAP -> doubleTap
        ShortcutGesture.SWIPE_RIGHT -> swipeRight
        ShortcutGesture.SWIPE_LEFT -> swipeLeft
    }

    /** The gestures that run [shortcut], for the label on its menu row. */
    fun gesturesFor(shortcut: ReaderShortcut): List<ShortcutGesture> =
        if (shortcut ==
            ReaderShortcut.NONE
        ) {
            emptyList()
        } else {
            ShortcutGesture.entries.filter { actionFor(it) == shortcut }
        }
}

object ReaderShortcuts {

    val DEFAULTS = ShortcutAssignments(
        longPress = ReaderShortcut.STYLED_SCREENSHOT,
        doubleTap = ReaderShortcut.BOOKMARK_PAGE,
        swipeRight = ReaderShortcut.NEXT_CHAPTER,
        swipeLeft = ReaderShortcut.AUTO_SCROLL,
    )

    fun choices(isTv: Boolean): List<ReaderShortcut> =
        if (isTv) ReaderShortcut.entries - ReaderShortcut.LONG_SCREENSHOT else ReaderShortcut.entries

    /** The rows of the shortcuts menu, in order. */
    private val MENU = listOf(
        ReaderShortcut.STYLED_SCREENSHOT,
        ReaderShortcut.LONG_SCREENSHOT,
        ReaderShortcut.BOOKMARK_PAGE,
        ReaderShortcut.AUTO_SCROLL,
        ReaderShortcut.SAVE_PAGE,
        ReaderShortcut.SHARE_PAGE,
        ReaderShortcut.CHAPTERS,
        ReaderShortcut.READING_MODE,
        ReaderShortcut.SLEEP_TIMER,
    )

    /** The menu rows the current reader can run: a long screenshot needs a long strip, auto-scroll a viewer for it. */
    fun menu(isLongStrip: Boolean, canAutoScroll: Boolean): List<ReaderShortcut> = MENU.filter {
        when (it) {
            ReaderShortcut.LONG_SCREENSHOT -> isLongStrip
            ReaderShortcut.AUTO_SCROLL -> canAutoScroll
            else -> true
        }
    }

    /** The gesture of a horizontal swipe of [dx], [dy], or null when it is too short or more vertical. */
    fun swipe(dx: Float, dy: Float, threshold: Float): ShortcutGesture? = when {
        abs(dx) < threshold || abs(dx) <= abs(dy) -> null
        dx > 0 -> ShortcutGesture.SWIPE_RIGHT
        else -> ShortcutGesture.SWIPE_LEFT
    }

    /** The 0 based page for a finger at [fraction] (0 top, 1 bottom) of the page slider. */
    fun pageIndexAt(fraction: Float, totalPages: Int): Int =
        (fraction.coerceIn(0f, 1f) * (totalPages - 1).coerceAtLeast(0)).roundToInt()

    /** How much of the page slider is filled for 1 based [currentPage]. */
    fun fillFraction(currentPage: Int, totalPages: Int): Float =
        if (totalPages <= 0) 0f else (currentPage.toFloat() / totalPages).coerceIn(0f, 1f)

    /** Whether the tiny page number pill shows: only while the controls are hidden. */
    fun pagePillVisible(menuVisible: Boolean, enabled: Boolean, currentPage: Int, totalPages: Int): Boolean =
        !menuVisible && enabled && currentPage > 0 && totalPages > 0

    /** Whether a drag over the page hides the controls. */
    fun hidesOnDrag(menuVisible: Boolean, enabled: Boolean): Boolean = menuVisible && enabled
}
