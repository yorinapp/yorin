package mihon.feature.sources

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class LnreaderLinkTest {

    @Test
    fun `lnreader deep link carries the repository address`() {
        val link = "lnreader://repo/add?url=https%3A%2F%2Fexample.org%2Fplugins%2Fplugins.min.json"
        SourceLinks.looksLikeLink(link) shouldBe true
        SourceLinks.normalize(link) shouldBe "https://example.org/plugins/plugins.min.json"
        SourceLinks.detect(SourceLinks.normalize(link)) shouldBe SourceLinkKind.NOVEL_REPO
    }

    @Test
    fun `lnreader scheme swap and plain links`() {
        SourceLinks.normalize("lnreader://example.org/plugins.min.json") shouldBe "https://example.org/plugins.min.json"
        SourceLinks.normalize("  https://example.org/a  ") shouldBe "https://example.org/a"
    }
}
