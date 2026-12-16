package eu.kanade.domain.extension.interactor

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class GetExtensionLanguagesTest {

    @Test
    fun `nothing discovered still lists the base set`() {
        GetExtensionLanguages.merge(emptySet(), emptyList(), "en") shouldBe listOf("all", "en")
    }

    @Test
    fun `device language joins the base set`() {
        GetExtensionLanguages.merge(emptySet(), emptyList(), "de") shouldBe listOf("all", "de", "en")
    }

    @Test
    fun `languages from every family are merged once, blanks dropped`() {
        val result = GetExtensionLanguages.merge(emptySet(), listOf("fr", "ja", null, "", "fr", "  "), "en")
        result.toSet() shouldBe setOf("all", "en", "fr", "ja")
        result.size shouldBe 4
    }

    @Test
    fun `enabled languages come first even when nothing lists them`() {
        val result = GetExtensionLanguages.merge(setOf("ja", "xx"), listOf("fr"), "en")
        result.take(2).toSet() shouldBe setOf("ja", "xx")
        result.drop(2).first() shouldBe "all"
        result.toSet() shouldBe setOf("ja", "xx", "fr", "all", "en")
    }
}
