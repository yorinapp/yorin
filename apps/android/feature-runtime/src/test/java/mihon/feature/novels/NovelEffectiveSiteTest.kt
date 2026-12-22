package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class NovelEffectiveSiteTest {

    private val used = listOf("files.real.net")
    private val declared = "https://example.invalid"

    @Test
    fun `a real declared site is kept`() {
        NovelEffectiveSite.of("https://novels.real.org", listOf("https://other.org/x"), used) shouldBe
            "https://novels.real.org"
    }

    @Test
    fun `a placeholder gives way to the first real absolute address, then a used host`() {
        NovelEffectiveSite.of(
            declared,
            listOf("/novel/a", "https://books.real.org/book/9?x=1", "https://f.real.net/a"),
            used,
        ) shouldBe "https://books.real.org"
        NovelEffectiveSite.of(declared, listOf("novel/a", "http://files.real.net:8080/a.epub")) shouldBe
            "http://files.real.net:8080"
        NovelEffectiveSite.of(declared, listOf("novel/a", null), used) shouldBe "https://files.real.net"
    }

    @Test
    fun `nothing real keeps the declared site`() {
        NovelEffectiveSite.of(declared, listOf("novel/a", "ftp://x.real.org/a"), listOf("a.test")) shouldBe declared
    }

    @Test
    fun `placeholder hosts are the unresolvable ones`() {
        listOf("a.invalid", "novels.example", "x.test", "localhost", "a.localhost", "EXAMPLE.").forEach {
            NovelEffectiveSite.isPlaceholder(it) shouldBe true
        }
        listOf("example.org", "contest.net", "novels.real.org").forEach {
            NovelEffectiveSite.isPlaceholder(it) shouldBe false
        }
    }
}
