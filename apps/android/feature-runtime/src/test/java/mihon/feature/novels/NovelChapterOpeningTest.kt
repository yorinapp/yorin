package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelChapterOpeningTest {

    @Test
    fun `splits a numbered title into a kicker and a title`() {
        NovelChapterOpening.of("Chapter 5: The Stair", 5.0, book = false) shouldBe
            NovelChapterOpening.Opening("Chapter 5", "The Stair")
        NovelChapterOpening.of("5. A Letter", 5.0, book = false) shouldBe
            NovelChapterOpening.Opening("Chapter 5", "A Letter")
        NovelChapterOpening.of("Ch. 12 - Low Tide", 12.0, book = false) shouldBe
            NovelChapterOpening.Opening("Chapter 12", "Low Tide")
    }

    @Test
    fun `keeps a title that has nothing left after the number`() {
        NovelChapterOpening.of("Chapter 5", 5.0, book = false) shouldBe
            NovelChapterOpening.Opening("Chapter 5", "Chapter 5")
    }

    @Test
    fun `does not strip another number`() {
        NovelChapterOpening.of("Chapter 50: Dusk", 5.0, book = false).title shouldBe "Chapter 50: Dusk"
    }

    @Test
    fun `books and unnumbered chapters get no kicker`() {
        NovelChapterOpening.of("Dusk", 3.0, book = true) shouldBe NovelChapterOpening.Opening("", "Dusk")
        NovelChapterOpening.of("Dusk", null, book = false) shouldBe NovelChapterOpening.Opening("", "Dusk")
    }
}
