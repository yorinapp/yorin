package mihon.feature.novels

import io.kotest.matchers.floats.plusOrMinus
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import org.junit.jupiter.api.Test

/** The PDF view rules, as desktop's `pdf.test.ts` has them. */
class PdfViewTest {

    private fun apply(m: FloatArray, r: Int, g: Int, b: Int): Triple<Float, Float, Float> {
        fun row(i: Int) = m[i * 5] * r + m[i * 5 + 1] * g + m[i * 5 + 2] * b + m[i * 5 + 4]
        return Triple(row(0), row(1), row(2))
    }

    @Test
    fun `fit page shows the whole page and fit width fills the width`() {
        PdfView.fitScale(PdfFit.WIDTH, 600f, 800f, 1200f, 900f) shouldBe 2f
        PdfView.fitScale(PdfFit.PAGE, 600f, 800f, 1200f, 900f) shouldBe 1.125f
        PdfView.fitScale(PdfFit.PAGE, 0f, 800f, 1200f, 900f) shouldBe 1f
    }

    @Test
    fun `stored prefs fall back to the defaults when unreadable`() {
        PdfView.parseBook(null) shouldBe PdfBookPrefs()
        PdfView.parseBook("nope") shouldBe PdfBookPrefs()
        val book = PdfBookPrefs(PdfFit.WIDTH, 2.5f)
        PdfView.parseBook(PdfView.encodeBook(book)) shouldBe book
        PdfView.parseBook("""{"fit":"width","zoom":99}""").zoom shouldBe 5f
        val view = PdfViewPrefs(PdfLayoutMode.SCROLL, PdfSpread.ON, false, PdfTheme.NIGHT, 0.8f, true)
        PdfView.parseView(PdfView.encodeView(view)) shouldBe view
        PdfView.parseView("""{"brightness":9,"theme":"x"}""") shouldBe PdfViewPrefs(brightness = 1.2f)
    }

    @Test
    fun `auto spread needs a wide window`() {
        PdfView.useSpread(PdfSpread.AUTO, 900f, 600f, 10) shouldBe true
        PdfView.useSpread(PdfSpread.AUTO, 400f, 800f, 10) shouldBe false
        PdfView.useSpread(PdfSpread.AUTO, 700f, 650f, 10) shouldBe false
        PdfView.useSpread(PdfSpread.ON, 300f, 800f, 10) shouldBe true
        PdfView.useSpread(PdfSpread.ON, 900f, 600f, 1) shouldBe false
        PdfView.useSpread(PdfSpread.OFF, 900f, 600f, 10) shouldBe false
    }

    @Test
    fun `the cover stays alone and pairs fall as in a printed book`() {
        PdfView.spreadPages(0, 7, true, true) shouldBe listOf(0)
        PdfView.spreadPages(1, 7, true, true) shouldBe listOf(1, 2)
        PdfView.spreadPages(2, 7, true, true) shouldBe listOf(1, 2)
        PdfView.spreadPages(6, 7, true, true) shouldBe listOf(5, 6)
        PdfView.spreadPages(6, 7, true, false) shouldBe listOf(6)
        PdfView.spreadPages(3, 7, true, false) shouldBe listOf(2, 3)
        PdfView.spreadPages(3, 7, false, true) shouldBe listOf(3)
        PdfView.spreadStarts(7, true, true) shouldBe listOf(0, 1, 3, 5)
        PdfView.spreadStarts(7, true, false) shouldBe listOf(0, 2, 4, 6)
        PdfView.spreadStarts(3, false, true) shouldBe listOf(0, 1, 2)
    }

    @Test
    fun `stepping moves a spread and stops at the ends`() {
        PdfView.spreadStep(0, 7, true, true, forward = true) shouldBe 1
        PdfView.spreadStep(1, 7, true, true, forward = true) shouldBe 3
        PdfView.spreadStep(3, 7, true, true, forward = false) shouldBe 1
        PdfView.spreadStep(1, 7, true, true, forward = false) shouldBe 0
        PdfView.spreadStep(0, 7, true, true, forward = false) shouldBe 0
        PdfView.spreadStep(5, 7, true, true, forward = true) shouldBe 6
        PdfView.spreadStep(6, 7, true, true, forward = true) shouldBe 6
    }

    private fun page(w: Int, h: Int, ink: (Int, Int) -> Boolean) =
        IntArray(w * h) { if (ink(it % w, it / w)) 0xFF000000.toInt() else 0xFFFFFFFF.toInt() }

    @Test
    fun `cropping finds the ink and pads it`() {
        val p = page(100, 100) { x, y -> x in 20..79 && y in 10..89 }
        val r = PdfView.cropRect(p, 100, 100)
        r.x0 shouldBe (0.185f plusOrMinus 0.001f)
        r.x1 shouldBe (0.815f plusOrMinus 0.001f)
        r.y0 shouldBe (0.085f plusOrMinus 0.001f)
        r.y1 shouldBe (0.915f plusOrMinus 0.001f)
    }

    @Test
    fun `blank, speck, tiny and full pages are shown whole`() {
        PdfView.cropRect(page(100, 100) { _, _ -> false }, 100, 100) shouldBe PdfRect.FULL
        PdfView.cropRect(page(100, 100) { x, y -> x == 50 && y == 50 }, 100, 100) shouldBe PdfRect.FULL
        PdfView.cropRect(page(100, 100) { x, y -> x in 40..49 && y in 40..49 }, 100, 100) shouldBe PdfRect.FULL
        PdfView.cropRect(page(100, 100) { x, y -> x in 1..98 && y in 1..98 }, 100, 100) shouldBe PdfRect.FULL
        PdfView.cropRect(IntArray(4), 2, 2) shouldBe PdfRect.FULL
    }

    @Test
    fun `a spread shares its top and bottom`() {
        val l = PdfView.levelRects(listOf(PdfRect(0.1f, 0.2f, 0.9f, 0.8f), PdfRect(0.05f, 0.1f, 0.95f, 0.9f)))
        l[0] shouldBe PdfRect(0.1f, 0.1f, 0.9f, 0.9f)
        l[1] shouldBe PdfRect(0.05f, 0.1f, 0.95f, 0.9f)
    }

    @Test
    fun `looks keep paper alone and invert for night and black`() {
        PdfView.lookMatrix(PdfTheme.PAPER, 1f) shouldBe null
        PdfView.lookMatrix(PdfTheme.PAPER, 0.8f) shouldNotBe null
        val black = PdfView.lookMatrix(PdfTheme.BLACK, 1f)!!
        val (r, g, b) = apply(black, 255, 255, 255)
        listOf(r, g, b).forEach { it shouldBe (0f plusOrMinus 0.5f) }
        val ink = apply(black, 0, 0, 0)
        ink.first shouldBe (255f plusOrMinus 0.5f)
        val night = apply(PdfView.lookMatrix(PdfTheme.NIGHT, 1f)!!, 255, 255, 255)
        night.first shouldBe (25.5f plusOrMinus 0.5f)
        // Photos: pure red stays reddish-warm after the hue turn (not left cyan as a plain invert would).
        val red = apply(black, 255, 0, 0)
        (red.first > red.second) shouldBe true
        apply(PdfView.lookMatrix(PdfTheme.PAPER, 0.5f)!!, 200, 100, 50).first shouldBe (100f plusOrMinus 0.5f)
    }

    @Test
    fun `the page under a scroll position`() {
        val tops = listOf(0f, 100f, 250f, 400f)
        PdfView.pageAtOffset(tops, 0f) shouldBe 0
        PdfView.pageAtOffset(tops, 99f) shouldBe 0
        PdfView.pageAtOffset(tops, 100f) shouldBe 1
        PdfView.pageAtOffset(tops, 9999f) shouldBe 3
        PdfView.pageAtOffset(tops, -5f) shouldBe 0
    }

    @Test
    fun `the status line counts the pages shown`() {
        PdfView.status(listOf(11), 340) shouldBe PdfView.Status(12, 12, 340, 3)
        PdfView.status(listOf(11, 12), 340) shouldBe PdfView.Status(12, 13, 340, 3)
        PdfView.status(listOf(339), 340)?.percent shouldBe 100
        PdfView.status(emptyList(), 340) shouldBe null
    }

    @Test
    fun `search folds case and accents`() {
        PdfView.fold("Café") shouldBe "cafe"
    }
}
