package eu.kanade.tachiyomi.ui.player

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

class FrameRateMatchTest {

    private fun hd(id: Int, rate: Float) = DisplayModeSpec(id, 1920, 1080, rate)

    private val hd60 = hd(1, 60f)
    private val hd5994 = hd(2, 59.94006f)
    private val hd50 = hd(3, 50f)
    private val hd24 = hd(4, 24f)
    private val hd23976 = hd(5, 23.976025f)
    private val shield = listOf(hd60, hd5994, hd50, hd24, hd23976)

    @Test
    fun `a film gets its exact rate, not 24 or a 60 Hz mode`() {
        assertEquals(hd23976, FrameRateMatch.pick(hd60, shield, 23.976f))
        assertEquals(hd23976, FrameRateMatch.pick(hd60, shield, 24000f / 1001))
        assertEquals(hd24, FrameRateMatch.pick(hd60, shield, 24f))
    }

    @Test
    fun `without the exact rate the lowest multiple wins`() {
        assertEquals(hd50, FrameRateMatch.pick(hd60, listOf(hd50, hd60), 25f))
        assertEquals(hd5994, FrameRateMatch.pick(hd60, shield, 29.97f))
        assertEquals(hd60, FrameRateMatch.pick(hd5994, listOf(hd60, hd(6, 120f)), 30f))
    }

    @Test
    fun `a mode that already fits stays`() {
        assertEquals(hd50, FrameRateMatch.pick(hd50, shield + hd(6, 25f), 25f))
        assertEquals(hd60, FrameRateMatch.pick(hd60, shield + hd(6, 30f), 30f))
        assertEquals(hd23976, FrameRateMatch.pick(hd23976, shield, 23.976f))
    }

    @Test
    fun `no fitting mode or an unknown rate changes nothing`() {
        assertNull(FrameRateMatch.pick(hd60, listOf(hd60, hd50), 23.976f))
        assertNull(FrameRateMatch.pick(hd60, shield, 120f))
        assertNull(FrameRateMatch.pick(hd60, shield, -1f))
        assertNull(FrameRateMatch.pick(hd60, shield, 0f))
        assertNull(FrameRateMatch.pick(hd60, shield, Float.NaN))
    }

    @Test
    fun `only modes at the current resolution count`() {
        val uhd23976 = DisplayModeSpec(7, 3840, 2160, 23.976025f)
        val uhd60 = DisplayModeSpec(8, 3840, 2160, 60f)
        assertNull(FrameRateMatch.pick(hd60, listOf(hd60, uhd23976), 23.976f))
        assertEquals(uhd23976, FrameRateMatch.pick(uhd60, shield + uhd60 + uhd23976, 23.976f))
    }
}
