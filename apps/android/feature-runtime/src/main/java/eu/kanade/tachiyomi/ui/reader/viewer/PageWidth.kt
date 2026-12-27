package eu.kanade.tachiyomi.ui.reader.viewer

import kotlin.math.abs

/** The reader's "Page width" on wide screens (a tablet or landscape): the share of the screen a page may fill. */
object PageWidth {

    /** The choices, in percent of the screen width; 100 is Full. */
    val choices = listOf(100, 90, 80, 70, 60, 50)

    const val FULL = 100

    /** Wide screens start at this smallest width, in dp. */
    const val TABLET_MIN_WIDTH_DP = 600

    /** True on a tablet or when the screen is wider than tall. */
    fun isWide(widthPx: Int, heightPx: Int, smallestWidthDp: Int): Boolean =
        widthPx > heightPx || smallestWidthDp >= TABLET_MIN_WIDTH_DP

    /** The nearest choice to [percent]. */
    fun snap(percent: Int): Int = choices.minBy { abs(it - percent) }

    /**
     * The width migrated from the old wide side padding: p% per side gives 100 - 2p, "same as phone" (-1,
     * or anything negative) gives Full.
     */
    fun fromWideSidePadding(wideSidePadding: Int): Int =
        if (wideSidePadding < 0) FULL else snap(100 - 2 * wideSidePadding)

    /** The side padding in percent that a strip of [widthPercent] leaves per side; -1 for Full. */
    fun sidePaddingPercent(widthPercent: Int): Int =
        if (widthPercent >= FULL) -1 else (100 - widthPercent) / 2

    /** The box's width in pixels for a container [containerPx] wide; the container itself when not [isWide] or Full. */
    fun boxWidth(containerPx: Int, widthPercent: Int, isWide: Boolean): Int =
        if (!isWide || widthPercent >= FULL) containerPx else (containerPx * widthPercent.coerceAtLeast(1) / 100)

    /** The padding on each side that centres a box of [widthPercent] in [containerPx]. */
    fun sidePaddingPx(containerPx: Int, widthPercent: Int, isWide: Boolean): Int =
        (containerPx - boxWidth(containerPx, widthPercent, isWide)) / 2
}
