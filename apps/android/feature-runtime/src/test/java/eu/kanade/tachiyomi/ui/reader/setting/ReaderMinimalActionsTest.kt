package eu.kanade.tachiyomi.ui.reader.setting

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class ReaderMinimalActionsTest {

    @Test
    fun `parse keeps the order`() {
        assertEquals(
            listOf(MinimalAction.SLEEP_TIMER, MinimalAction.ROTATION_LOCK),
            MinimalActions.parse("sleepTimer,rotationLock"),
        )
    }

    @Test
    fun `parse caps at three`() {
        val parsed = MinimalActions.parse("rotationLock,cropBorders,bookmarkChapter,savePage")
        assertEquals(3, parsed.size)
        assertEquals(MinimalAction.BOOKMARK_CHAPTER, parsed.last())
    }

    @Test
    fun `parse drops unknown ids and repeats`() {
        assertEquals(
            listOf(MinimalAction.CROP_BORDERS, MinimalAction.SHARE_PAGE),
            MinimalActions.parse("nope, cropBorders,,cropBorders,sharePage,"),
        )
        assertEquals(emptyList<MinimalAction>(), MinimalActions.parse(""))
    }

    @Test
    fun `TV ignores unavailable buttons before counting slots`() {
        val stored = "longScreenshot,rotationLock,cropBorders,sharePage,sleepTimer,savePage"
        assertEquals(
            listOf(MinimalAction.CROP_BORDERS, MinimalAction.SHARE_PAGE, MinimalAction.SLEEP_TIMER),
            MinimalActions.parse(stored, supportsOrientationLock = false, supportsTouchGestures = false),
        )
        assertEquals(
            listOf(MinimalAction.LONG_SCREENSHOT, MinimalAction.ROTATION_LOCK, MinimalAction.CROP_BORDERS),
            MinimalActions.parse(stored, supportsOrientationLock = true, supportsTouchGestures = true),
        )
    }

    @Test
    fun `serialize round trips and caps`() {
        val all = MinimalAction.entries
        assertEquals(MinimalActions.parse(MinimalActions.serialize(all)), all.take(3))
    }

    @Test
    fun `migration follows the old toggles`() {
        assertEquals(
            listOf(MinimalAction.ROTATION_LOCK, MinimalAction.CROP_BORDERS),
            MinimalActions.migrate(rotationLock = true, cropBorders = true),
        )
        assertEquals(listOf(MinimalAction.CROP_BORDERS), MinimalActions.migrate(false, true))
        assertEquals(emptyList<MinimalAction>(), MinimalActions.migrate(false, false))
    }

    @Test
    fun `slider keys fall back to today's layout`() {
        assertEquals(MinimalSliderSide.BOTTOM, MinimalSliderSide.fromKey("bottom"))
        assertEquals(MinimalSliderSide.LEFT, MinimalSliderSide.fromKey("diagonal"))
        assertEquals(MinimalSliderPlacement.HIGH, MinimalSliderPlacement.fromKey("high"))
        assertEquals(MinimalSliderPlacement.LOW, MinimalSliderPlacement.fromKey(null))
    }

    @Test
    fun `buttons side defaults opposite the slider until chosen`() {
        assertEquals(MinimalButtonsSide.RIGHT, MinimalButtonsSide.resolve("", MinimalSliderSide.LEFT))
        assertEquals(MinimalButtonsSide.RIGHT, MinimalButtonsSide.resolve(null, MinimalSliderSide.BOTTOM))
        assertEquals(MinimalButtonsSide.LEFT, MinimalButtonsSide.resolve("", MinimalSliderSide.RIGHT))
        assertEquals(MinimalButtonsSide.LEFT, MinimalButtonsSide.resolve("left", MinimalSliderSide.LEFT))
        assertEquals(MinimalButtonsSide.RIGHT, MinimalButtonsSide.resolve("right", MinimalSliderSide.RIGHT))
    }

    @Test
    fun `placements run low to high with lower middle halfway`() {
        assertEquals(
            listOf("low", "lowerMiddle", "middle", "high"),
            MinimalSliderPlacement.entries.map { it.key },
        )
        assertEquals(MinimalSliderPlacement.LOWER_MIDDLE, MinimalSliderPlacement.fromKey("lowerMiddle"))
        assertEquals(
            listOf(0f, 0.25f, 0.5f, 1f),
            MinimalSliderPlacement.entries.map { it.fraction },
        )
        assertEquals(1f, MinimalSliderPlacement.LOW.bias)
        assertEquals(0.5f, MinimalSliderPlacement.LOWER_MIDDLE.bias)
        assertEquals(-1f, MinimalSliderPlacement.HIGH.bias)
    }
}
