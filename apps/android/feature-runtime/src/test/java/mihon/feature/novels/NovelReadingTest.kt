package mihon.feature.novels

import io.kotest.matchers.shouldBe
import mihon.feature.novels.NovelReadingMath.TimeLeft
import org.junit.jupiter.api.Test

class NovelReadingTest {

    @Test
    fun `words are counted outside tags`() {
        NovelReadingMath.wordCount("<p>One two  <b>three</b></p>\n<p>four</p>") shouldBe 4
        NovelReadingMath.wordCount("") shouldBe 0
    }

    @Test
    fun `the measured speed replaces the default after ten minutes, within limits`() {
        NovelReadingMath.wordsPerMinute(1000.0, 5 * 60_000L) shouldBe 230.0
        NovelReadingMath.wordsPerMinute(3000.0, 10 * 60_000L) shouldBe 300.0
        NovelReadingMath.wordsPerMinute(100_000.0, 10 * 60_000L) shouldBe 600.0
        NovelReadingMath.wordsPerMinute(10.0, 10 * 60_000L) shouldBe 80.0
    }

    @Test
    fun `time left rounds like the other apps`() {
        NovelReadingMath.timeLeft(0.0) shouldBe TimeLeft.None
        NovelReadingMath.timeLeft(0.3) shouldBe TimeLeft.UnderMinute
        NovelReadingMath.timeLeft(6.2) shouldBe TimeLeft.Minutes(6)
        NovelReadingMath.timeLeft(180.0) shouldBe TimeLeft.Hours(3, 0, true)
        NovelReadingMath.timeLeft(80.0) shouldBe TimeLeft.Hours(1, 20, false)
        NovelReadingMath.timeLeft(63.0) shouldBe TimeLeft.Hours(1, 0, true)
        NovelReadingMath.timeLeft(10 * 60 + 40.0) shouldBe TimeLeft.Hours(11, 0, true)
    }

    @Test
    fun `volume and chapter numbers come from the name`() {
        NovelChapterNaming.volume("Vol. 3 Ch. 12") shouldBe 3.0
        NovelChapterNaming.chapterNumber("Vol. 3 Ch. 12") shouldBe 12.0
        NovelChapterNaming.chapterNumber("Volume 2 - Chapter 7.5") shouldBe 7.5
        NovelChapterNaming.volume("Prologue") shouldBe null
        NovelChapterNaming.formatNumber(48.0) shouldBe "48"
        NovelChapterNaming.formatNumber(7.5) shouldBe "7.5"
    }

    @Test
    fun `chapters group by volume in order of first appearance`() {
        val groups = NovelChapterGrouping.groups(listOf(1.0, 1.0, -1.0, 2.0, -1.0)) { it }
        groups.map { it.volume } shouldBe listOf(1.0, null, 2.0)
        groups.map { it.items.size } shouldBe listOf(2, 2, 1)
    }

    @Test
    fun `status words map to codes`() {
        NovelStatus.code("Ongoing") shouldBe 1L
        NovelStatus.code("On Hiatus") shouldBe 6L
        NovelStatus.code("whatever") shouldBe null
    }
}
