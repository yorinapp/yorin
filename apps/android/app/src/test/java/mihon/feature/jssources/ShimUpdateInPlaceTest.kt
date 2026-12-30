package mihon.feature.jssources

import io.kotest.matchers.shouldBe
import mihon.feature.novels.ireader.IReaderEntry
import org.junit.jupiter.api.Test

/** The update-in-place flow: a newer listing replaces a source under the same package and source id. */
class ShimUpdateInPlaceTest {

    private fun entry(version: String) = ShimRepoEntry(
        format = ShimFormat.SEANIME,
        repoUrl = "https://example.org/ext.json",
        id = "reader",
        name = "Reader",
        version = version,
        lang = "en",
        nsfw = false,
        iconUrl = null,
        websiteUrl = null,
        raw = kotlinx.serialization.json.JsonObject(emptyMap()),
        codeUrl = null,
        inlineCode = "code".toByteArray(),
    )

    @Test
    fun `a newer version keeps the package, so settings and secrets stay`() {
        entry("1.0.0").pkg shouldBe entry("1.1.0").pkg
        ShimVersions.isNewer("1.1.0", "1.0.0") shouldBe true
    }

    @Test
    fun `ireader updates pick the newest supported entry of the same id`() {
        val index = """
            [
              {"id":"reader","pkg":"a","name":"IReader: Reader","lang":"en","version":"1.2","js":"reader.js"},
              {"id":"reader","pkg":"a","name":"IReader: Reader","lang":"en","version":"1.10","js":"reader2.js"},
              {"id":"reader","pkg":"a","name":"IReader: Reader","lang":"en","version":"2.0"},
              {"id":"other","pkg":"b","name":"IReader: Other","lang":"en","version":"9","js":"other.js"}
            ]
        """.trimIndent()
        val entries = IReaderEntry.parse("https://example.org/index.min.json", index)
        val installed = listOf("reader" to "1.2", "missing" to "1")
        val found = IReaderEntry.updates(installed, entries, { it.first }, { it.second })
        found.size shouldBe 1
        found[0].second.version shouldBe "1.10"
        IReaderEntry.updates(listOf("reader" to "1.10"), entries, { it.first }, { it.second }) shouldBe emptyList()
    }
}
