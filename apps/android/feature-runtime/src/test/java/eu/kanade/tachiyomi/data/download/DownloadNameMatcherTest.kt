package eu.kanade.tachiyomi.data.download

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class DownloadNameMatcherTest {

    @Test
    fun `strips the id from series folders`() {
        DownloadNameMatcher.stripIdSuffix("As Your Heart Leads You [1768]") shouldBe "As Your Heart Leads You"
        DownloadNameMatcher.stripIdSuffix(
            "I Am in a Secret Relationship With the Emperor, But I Don't Know It [53]",
        ) shouldBe "I Am in a Secret Relationship With the Emperor, But I Don't Know It"
        DownloadNameMatcher.stripIdSuffix("Loved") shouldBe null
        DownloadNameMatcher.stripIdSuffix("Duchess in Ruins") shouldBe null
    }

    @Test
    fun `strips the id from arabic chapter files before the extension`() {
        DownloadNameMatcher.stripIdSuffix("الفصل 39 [169933].cbz") shouldBe "الفصل 39.cbz"
        DownloadNameMatcher.stripIdSuffix("الفصل 26 [153177]") shouldBe "الفصل 26"
        DownloadNameMatcher.stripIdSuffix("[1] الفصل") shouldBe null
        DownloadNameMatcher.stripIdSuffix("Series_[7]") shouldBe "Series"
    }

    @Test
    fun `ignores brackets that are not a numeric id at the end`() {
        DownloadNameMatcher.stripIdSuffix("Title [abc]") shouldBe null
        DownloadNameMatcher.stripIdSuffix("[53]") shouldBe null
        DownloadNameMatcher.stripIdSuffix("Title [53] Part 2") shouldBe null
    }

    @Test
    fun `an exact name wins over an id name`() {
        val available = listOf("Chapter 2 [2]", "Chapter 2 [2] [88]", "Chapter 2")
        DownloadNameMatcher.resolve(listOf("Chapter 2 [2]"), available) shouldBe "Chapter 2 [2]"
        DownloadNameMatcher.resolve(listOf("Chapter 2"), available) shouldBe "Chapter 2"
    }

    @Test
    fun `finds an id name when the exact one is missing`() {
        val available = setOf("الفصل 39 [169933].cbz", "الفصل 26 [153177].cbz", "Loved")
        DownloadNameMatcher.resolve(listOf("الفصل 39.cbz"), available) shouldBe "الفصل 39 [169933].cbz"
        DownloadNameMatcher.resolve(listOf("الفصل 40.cbz"), available) shouldBe null
        DownloadNameMatcher.resolve(listOf("loved"), available) shouldBe null
        DownloadNameMatcher.resolve(listOf("the grand duchess"), setOf("The Grand Duchess [1771]")) shouldBe
            "The Grand Duchess [1771]"
    }
}
