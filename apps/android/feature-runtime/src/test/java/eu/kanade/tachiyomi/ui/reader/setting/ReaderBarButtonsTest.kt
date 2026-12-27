package eu.kanade.tachiyomi.ui.reader.setting

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class ReaderBarButtonsTest {

    @Test
    fun `standard matches iOS and has Translate`() {
        assertEquals(
            listOf(
                ReaderBarButton.READING_MODE,
                ReaderBarButton.TRANSLATE,
                ReaderBarButton.AUTO_SCROLL,
                ReaderBarButton.SCREENSHOT,
            ),
            ReaderBarButtons.STANDARD,
        )
    }

    @Test
    fun `initial adds Rotation and Crop only when they were on`() {
        assertEquals(ReaderBarButtons.STANDARD, ReaderBarButtons.initial(rotationLock = false, cropBorders = false))
        assertEquals(
            listOf(
                ReaderBarButton.READING_MODE,
                ReaderBarButton.TRANSLATE,
                ReaderBarButton.ROTATION_LOCK,
                ReaderBarButton.CROP_BORDERS,
                ReaderBarButton.AUTO_SCROLL,
                ReaderBarButton.SCREENSHOT,
            ),
            ReaderBarButtons.initial(rotationLock = true, cropBorders = true),
        )
    }

    @Test
    fun `parse keeps the order and drops unknown ids and repeats`() {
        assertEquals(
            listOf(ReaderBarButton.AUTO_SCROLL, ReaderBarButton.TRANSLATE),
            ReaderBarButtons.parse("autoScroll, nope,translate,,autoScroll"),
        )
    }

    @Test
    fun `an empty list is a choice`() {
        assertEquals(emptyList<ReaderBarButton>(), ReaderBarButtons.parse(""))
        assertEquals("", ReaderBarButtons.serialize(emptyList()))
    }

    @Test
    fun `serialize round trips`() {
        val chosen = listOf(ReaderBarButton.SCREENSHOT, ReaderBarButton.READING_MODE)
        assertEquals(chosen, ReaderBarButtons.parse(ReaderBarButtons.serialize(chosen)))
    }
}
