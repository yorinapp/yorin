package mihon.feature.sources

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class SourceLinksAidokuTest {

    @Test
    fun `an aidoku deep link is the list address inside it`() {
        SourceLinks.unwrap("aidoku://addSourceList?url=https%3A%2F%2Fexample.org%2Frepo%2Findex.min.json") shouldBe
            "https://example.org/repo/index.min.json"
        SourceLinks.unwrap("aidoku://addSourceList?name=x&url=https://example.org/index.min.json") shouldBe
            "https://example.org/index.min.json"
    }

    @Test
    fun `other text is left as it is`() {
        SourceLinks.unwrap("https://example.org/index.min.json") shouldBe "https://example.org/index.min.json"
        SourceLinks.unwrap("aidoku://other") shouldBe "aidoku://other"
        SourceLinks.unwrap("one piece") shouldBe "one piece"
    }

    @Test
    fun `a deep link is a link and is read as an Aidoku list`() {
        SourceLinks.looksLikeLink("aidoku://addSourceList?url=https://example.org/index.min.json") shouldBe true
        SourceLinks.detect("aidoku://addSourceList?url=https://example.org/index.min.json") shouldBe
            SourceLinkKind.AIDOKU_LIST
    }
}
