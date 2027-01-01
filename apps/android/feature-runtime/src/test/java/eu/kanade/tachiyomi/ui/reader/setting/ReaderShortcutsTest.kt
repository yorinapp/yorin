package eu.kanade.tachiyomi.ui.reader.setting

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ReaderShortcutsTest {

    @Test
    fun `defaults`() {
        val d = ReaderShortcuts.DEFAULTS
        assertEquals(ReaderShortcut.STYLED_SCREENSHOT, d.actionFor(ShortcutGesture.LONG_PRESS))
        assertEquals(ReaderShortcut.BOOKMARK_PAGE, d.actionFor(ShortcutGesture.DOUBLE_TAP))
        assertEquals(ReaderShortcut.NEXT_CHAPTER, d.actionFor(ShortcutGesture.SWIPE_RIGHT))
        assertEquals(ReaderShortcut.AUTO_SCROLL, d.actionFor(ShortcutGesture.SWIPE_LEFT))
    }

    @Test
    fun `a shortcut lists every gesture that runs it`() {
        val a = ReaderShortcuts.DEFAULTS.copy(swipeLeft = ReaderShortcut.BOOKMARK_PAGE)
        assertEquals(
            listOf(ShortcutGesture.DOUBLE_TAP, ShortcutGesture.SWIPE_LEFT),
            a.gesturesFor(ReaderShortcut.BOOKMARK_PAGE),
        )
        assertTrue(a.gesturesFor(ReaderShortcut.NONE).isEmpty())
    }

    @Test
    fun `TV shortcut picker excludes only touch-only capture and preserves assignment order`() {
        val tv = ReaderShortcuts.choices(isTv = true)
        assertFalse(ReaderShortcut.LONG_SCREENSHOT in tv)
        assertEquals(ReaderShortcut.NONE, tv.first())
        assertTrue(ReaderShortcut.NEXT_CHAPTER in tv)
        assertEquals(ReaderShortcut.entries - ReaderShortcut.LONG_SCREENSHOT, tv)
        assertEquals(ReaderShortcut.entries, ReaderShortcuts.choices(isTv = false))
    }

    @Test
    fun `menu leaves out what this reader cannot do`() {
        val strip = ReaderShortcuts.menu(isLongStrip = true, canAutoScroll = true)
        assertTrue(ReaderShortcut.LONG_SCREENSHOT in strip)
        assertTrue(ReaderShortcut.AUTO_SCROLL in strip)
        val paged = ReaderShortcuts.menu(isLongStrip = false, canAutoScroll = false)
        assertFalse(ReaderShortcut.LONG_SCREENSHOT in paged)
        assertFalse(ReaderShortcut.AUTO_SCROLL in paged)
        assertFalse(ReaderShortcut.NEXT_CHAPTER in strip)
    }

    @Test
    fun `swipe needs distance and a mostly horizontal move`() {
        assertEquals(ShortcutGesture.SWIPE_RIGHT, ReaderShortcuts.swipe(80f, 10f, 48f))
        assertEquals(ShortcutGesture.SWIPE_LEFT, ReaderShortcuts.swipe(-80f, -10f, 48f))
        assertNull(ReaderShortcuts.swipe(30f, 0f, 48f))
        assertNull(ReaderShortcuts.swipe(60f, 90f, 48f))
    }

    @Test
    fun `slider maps finger to page and page to fill`() {
        assertEquals(0, ReaderShortcuts.pageIndexAt(-0.2f, 110))
        assertEquals(109, ReaderShortcuts.pageIndexAt(1.5f, 110))
        assertEquals(55, ReaderShortcuts.pageIndexAt(0.5f, 111))
        assertEquals(0, ReaderShortcuts.pageIndexAt(0.7f, 1))
        assertEquals(0.5f, ReaderShortcuts.fillFraction(5, 10))
        assertEquals(0f, ReaderShortcuts.fillFraction(1, 0))
    }

    @Test
    fun `pill and hide on drag visibility`() {
        assertTrue(ReaderShortcuts.pagePillVisible(false, true, 12, 110))
        assertFalse(ReaderShortcuts.pagePillVisible(true, true, 12, 110))
        assertFalse(ReaderShortcuts.pagePillVisible(false, false, 12, 110))
        assertFalse(ReaderShortcuts.pagePillVisible(false, true, 0, 110))
        assertTrue(ReaderShortcuts.hidesOnDrag(menuVisible = true, enabled = true))
        assertFalse(ReaderShortcuts.hidesOnDrag(menuVisible = true, enabled = false))
        assertFalse(ReaderShortcuts.hidesOnDrag(menuVisible = false, enabled = true))
    }
}
