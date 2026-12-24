package yorin.core.translation

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/** One block per caption (lettering item 18) and the fit of a block into its room (items 19 and 21). */
class MangaBlocksTest {
    private val pw = 800.0
    private val ph = 1200.0

    private fun line(x: Double, y: Double, w: Double, h: Double, text: String) =
        TranslationOcrLine(x / pw, y / ph, w / pw, h / ph, text, 1.0)

    private fun box(x: Double, y: Double, w: Double, h: Double) = TranslationBox(x / pw, y / ph, w / pw, h / ph)

    private val caption = listOf(
        line(575.0, 150.0, 50.0, 30.0, "My"),
        line(530.0, 184.0, 140.0, 30.0, "room from"),
        line(540.0, 218.0, 120.0, 30.0, "a couple"),
        line(535.0, 252.0, 130.0, 30.0, "years ago"),
        line(588.0, 296.0, 24.0, 10.0, "…"),
    )

    private fun blocks(page: TranslationPage, groups: List<List<Int>>) = TranslationManga.inReadingOrder(
        groups.map { g -> TranslationManga.block(g.map { it to page.lines[it] }, pw, ph) },
        TranslationReadingMode.MANGA,
    )

    private fun mono(s: String, size: Double) = s.codePointCount(0, s.length) * size * 0.5

    @Test
    fun coreLeavesTheShortLastLineOnItsOwn() {
        val page = TranslationPage(pw, ph, caption)
        assertEquals(2, TranslationManga.balloons(page, TranslationReadingMode.MANGA).size)
    }

    @Test
    fun splitCaptionInOneBoxBecomesOneBlock() {
        val page = TranslationPage(pw, ph, caption)
        val tone = box(480.0, 120.0, 250.0, 330.0)
        val regions = (0 until 5).associateWith { tone }
        val out = TranslationManga.mergeBlocks(
            blocks(page, listOf(listOf(0, 1), listOf(2, 3), listOf(4))),
            page,
            regions,
            TranslationReadingMode.MANGA,
        )
        assertEquals(1, out.size)
        assertEquals(listOf(0, 1, 2, 3, 4), out[0].lines)
        assertEquals("My room from a couple years ago …", out[0].text)
        assertEquals(1, out[0].id)
    }

    @Test
    fun freeTextLinesWithoutRegionsMerge() {
        val page = TranslationPage(
            pw,
            ph,
            listOf(line(140.0, 270.0, 150.0, 32.0, "I'm back in"), line(150.0, 310.0, 130.0, 32.0, "this town.")),
        )
        val out = TranslationManga.mergeBlocks(
            blocks(page, listOf(listOf(0), listOf(1))),
            page,
            emptyMap(),
            TranslationReadingMode.MANGA,
        )
        assertEquals(listOf(listOf(0, 1)), out.map { it.lines })
    }

    @Test
    fun linesInDifferentBoxesStayApart() {
        val page = TranslationPage(pw, ph, caption)
        val regions = HashMap<Int, TranslationBox>()
        for (i in 0 until 2) regions[i] = box(480.0, 120.0, 250.0, 100.0)
        for (i in 2 until 5) regions[i] = box(480.0, 214.0, 250.0, 120.0)
        val out = TranslationManga.mergeBlocks(
            blocks(page, listOf(listOf(0, 1), listOf(2, 3, 4))),
            page,
            regions,
            TranslationReadingMode.MANGA,
        )
        assertEquals(2, out.size)
    }

    @Test
    fun mergeRuleNumbers() {
        val a = TranslationBox(100.0, 100.0, 200.0, 30.0)
        fun below(gap: Double, h: Double = 30.0, x: Double = 100.0, w: Double = 200.0, text: String = "two") =
            TranslationManga.continuesBlock(a, "one", TranslationBox(x, 130 + gap, w, h), text)
        assertTrue(below(35.0))
        assertFalse(below(37.0))
        assertTrue(below(4.0, h = 40.0))
        assertFalse(below(4.0, h = 44.0))
        assertTrue(below(4.0, h = 10.0, x = 190.0, w = 20.0, text = "…"))
        assertTrue(below(4.0, x = 170.0, w = 60.0))
        assertTrue(below(4.0, x = 100.0, w = 90.0))
        assertFalse(below(4.0, x = 160.0, w = 200.0))
        assertFalse(below(4.0, x = 400.0, w = 100.0))
    }

    @Test
    fun verticalBlocksAreLeftAlone() {
        val page = TranslationPage(
            pw,
            ph,
            listOf(line(500.0, 100.0, 30.0, 200.0, "縦書き"), line(500.0, 320.0, 30.0, 200.0, "の文")),
        )
        val input = blocks(page, listOf(listOf(0), listOf(1)))
        assertEquals(input, TranslationManga.mergeBlocks(input, page, emptyMap(), TranslationReadingMode.MANGA))
    }

    @Test
    fun roomIsTheCaptionInsetOrTheTextGrownByFifteenPercent() {
        val text = TranslationBox(100.0, 100.0, 200.0, 60.0)
        assertEquals(TranslationBox(85.0, 95.5, 230.0, 69.0), TranslationManga.letteringRoom(text, null, 30.0))
        val caption = TranslationBox(80.0, 60.0, 260.0, 160.0)
        assertEquals(TranslationBox(87.5, 67.5, 245.0, 145.0), TranslationManga.letteringRoom(text, caption, 30.0))
    }

    @Test
    fun fitKeepsTheOriginalSizeWhenThereIsRoom() {
        val fit = TranslationManga.fitBlock("Vratio sam se u ovaj grad.", 400.0, 200.0, 30.0, measure = ::mono)
        assertEquals(30.0, fit.size)
        assertFalse(fit.overflow)
        assertEquals(listOf("Vratio sam se u ovaj grad."), fit.lines)
    }

    @Test
    fun fitShrinksAndRewrapsInsideTheRoom() {
        val text = "Moja soba pre nekoliko godina …"
        val fit = TranslationManga.fitBlock(text, 150.0, 120.0, 30.0, measure = ::mono)
        assertTrue(fit.size < 30)
        assertTrue(fit.size >= 30 * 0.45)
        assertFalse(fit.overflow)
        assertTrue(fit.lines.size * fit.size * 1.12 <= 120)
        assertTrue(fit.lines.all { mono(it, fit.size) <= 150 })
        assertEquals(text, fit.lines.joinToString(" "))
    }

    @Test
    fun fitStopsAtNearlyHalfTheOriginalSize() {
        val fit = TranslationManga.fitBlock(
            "Nije prošlo toliko dugo, ne dovoljno da zaboravim dane provedene ovde.",
            60.0,
            40.0,
            30.0,
            measure = ::mono,
        )
        assertEquals(13.5, fit.size)
        assertTrue(fit.overflow)
    }

    @Test
    fun fixedSizeIsTheStart() {
        assertEquals(
            18.0,
            TranslationManga.fitBlock("Kratko", 400.0, 200.0, 30.0, fixedSize = 18.0, measure = ::mono).size,
        )
    }

    @Test
    fun outlinedLettersWallInTheirOwnTextBoxAreNoBalloon() {
        val text = TranslationBox(200.0, 300.0, 330.0, 90.0)
        // The flood's rect: the text box plus about 3 px of outline per side.
        assertTrue(TranslationManga.isWalledInText(text, TranslationBox(197.0, 297.0, 336.0, 96.0), 34.0))
        // A real balloon, much bigger than its text.
        assertFalse(TranslationManga.isWalledInText(text, TranslationBox(120.0, 240.0, 500.0, 220.0), 34.0))
    }
}
