package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

/** The PDF position rules, as desktop's `pdf.test.ts` has them. */
class NovelPdfTest {

    @Test
    fun `the locator carries the chapter key and the page index`() {
        NovelPdf.locator("42", 7) shouldBe """{"chapter":"42","page":7}"""
        NovelPdf.locator("42", -3) shouldBe """{"chapter":"42","page":0}"""
    }

    @Test
    fun `a saved page is kept inside the document`() {
        NovelPdf.pageFromLocator("""{"chapter":"42","page":7}""", 20) shouldBe 7
        NovelPdf.pageFromLocator("""{"chapter":"42","page":99}""", 20) shouldBe 19
        NovelPdf.pageFromLocator("""{"chapter":"42","page":-4}""", 20) shouldBe 0
        NovelPdf.pageFromLocator("""{"chapter":"42","page":2.9}""", 20) shouldBe 2
    }

    @Test
    fun `no locator or an unreadable one starts at the first page`() {
        NovelPdf.pageFromLocator(null, 20) shouldBe 0
        NovelPdf.pageFromLocator("not json", 20) shouldBe 0
        NovelPdf.pageFromLocator("""{"chapter":"42"}""", 20) shouldBe 0
        NovelPdf.pageFromLocator("""{"page":"3"}""", 20) shouldBe 0
        NovelPdf.pageFromLocator("""{"page":3}""", 0) shouldBe 0
    }

    @Test
    fun `progress is the page number over the total`() {
        NovelPdf.progress(0, 10) shouldBe 0.1
        NovelPdf.progress(9, 10) shouldBe 1.0
        NovelPdf.progress(40, 10) shouldBe 1.0
        NovelPdf.progress(0, 0) shouldBe 0.0
    }
}
