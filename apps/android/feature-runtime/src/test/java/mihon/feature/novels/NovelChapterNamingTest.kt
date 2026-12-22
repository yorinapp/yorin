package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelChapterNamingTest {

    @Test
    fun `books show chapter names, other novels show numbers`() {
        NovelChapterNaming.displayNumber(3.0, isBook = false) shouldBe "3"
        NovelChapterNaming.displayNumber(7.5, isBook = false) shouldBe "7.5"
        NovelChapterNaming.displayNumber(3.0, isBook = true) shouldBe null
        NovelChapterNaming.displayNumber(-1.0, isBook = false) shouldBe null
    }
}
