package eu.kanade.presentation.reader

import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ReadingModeSelectionTest {

    @Test
    fun `TV focuses and checks the inherited mode without turning it into an override`() {
        for (mode in ReadingMode.entries - ReadingMode.DEFAULT) {
            val selection = ReadingModeSelection(ReadingMode.DEFAULT, mode, isTv = true, picked = null)

            assertEquals(mode, selection.initial)
            assertEquals(mode, selection.checked)
            assertEquals(ReadingMode.DEFAULT, selection.toApply)
            assertFalse(selection.canRevert)
        }
    }

    @Test
    fun `explicitly picking the inherited mode pins it to the series`() {
        val selection = ReadingModeSelection(
            stored = ReadingMode.DEFAULT,
            resolved = ReadingMode.WEBTOON,
            isTv = true,
            picked = ReadingMode.WEBTOON,
        )

        assertEquals(ReadingMode.WEBTOON, selection.toApply)
    }

    @Test
    fun `changing an override moves the check but not the initial focus and keeps revert available`() {
        val selection = ReadingModeSelection(
            stored = ReadingMode.VERTICAL,
            resolved = ReadingMode.VERTICAL,
            isTv = true,
            picked = ReadingMode.LEFT_TO_RIGHT,
        )

        assertEquals(ReadingMode.VERTICAL, selection.initial)
        assertEquals(ReadingMode.LEFT_TO_RIGHT, selection.checked)
        assertEquals(ReadingMode.LEFT_TO_RIGHT, selection.toApply)
        assertTrue(selection.canRevert)
    }

    @Test
    fun `phones leave the grid unchecked when following the default`() {
        val selection = ReadingModeSelection(ReadingMode.DEFAULT, ReadingMode.VERTICAL, isTv = false, picked = null)

        assertEquals(ReadingMode.DEFAULT, selection.checked)
        assertEquals(ReadingMode.DEFAULT, selection.toApply)
        assertFalse(selection.canRevert)
    }
}
