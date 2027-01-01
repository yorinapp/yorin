package eu.kanade.tachiyomi.ui.reader.viewer

import androidx.compose.ui.geometry.Offset
import eu.kanade.tachiyomi.ui.reader.setting.ReaderPreferences
import eu.kanade.tachiyomi.ui.reader.viewer.navigation.DisabledNavigation
import eu.kanade.tachiyomi.ui.reader.viewer.navigation.EdgeNavigation
import eu.kanade.tachiyomi.ui.reader.viewer.navigation.KindlishNavigation
import eu.kanade.tachiyomi.ui.reader.viewer.navigation.LNavigation
import eu.kanade.tachiyomi.ui.reader.viewer.navigation.RightAndLeftNavigation
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class TapGuardTest {

    @Test
    fun `a tap on moving content only stops it`() {
        assertTrue(isTapStoppingMotion(true))
        assertFalse(isTapStoppingMotion(false))
    }

    @Test
    fun `drag beyond slop is reported once`() {
        val tracker = DragSlopTracker(8)
        tracker.onDown(100f, 100f)
        assertFalse(tracker.onMove(104f, 106f))
        assertTrue(tracker.onMove(100f, 109f))
        assertFalse(tracker.onMove(100f, 200f))
        tracker.onDown(0f, 0f)
        assertTrue(tracker.onMove(-9f, 0f))
    }

    @Test
    fun `menu comes only from the layout's menu region`() {
        val none = ReaderPreferences.TappingInvertMode.NONE
        val edges = listOf(0.05f, 0.95f)
        val edge = EdgeNavigation(none, false)
        val lNav = LNavigation(none, false)
        val sides = RightAndLeftNavigation(none, false)
        val kindle = KindlishNavigation(none, false)
        for (nav in listOf(edge, lNav, sides, kindle)) {
            for (x in edges) {
                for (y in listOf(0.5f, 0.9f)) {
                    assertTrue(
                        nav.getAction(Offset(x, y)) != ViewerNavigation.Action.MENU,
                        "${nav.javaClass.simpleName} $x,$y",
                    )
                }
            }
        }
        assertEquals(ViewerNavigation.Action.MENU, edge.getAction(Offset(0.5f, 0.3f)))
        assertEquals(ViewerNavigation.Action.MENU, sides.getAction(Offset(0.5f, 0.5f)))
        assertEquals(ViewerNavigation.Action.MENU, DisabledNavigation(none, false).getAction(Offset(0.1f, 0.1f)))
    }
}
