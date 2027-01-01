package mihon.feature.aidoku

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class AidokuListsTest {

    private fun entry(id: String, version: Int) =
        AidokuEntry(id = id, name = id, version = version, lang = "en", packageUrl = "$id-$version.aix", appId = 1)

    @Test
    fun `a source two lists name is on both, offered in its newest version`() {
        val merged = mergeAidokuLists(
            mapOf(
                "mirror" to listOf(entry("en.demo", 1)),
                "community" to listOf(entry("en.demo", 2), entry("en.other", 1)),
            ),
        )

        merged.entries.map { it.id to it.version } shouldBe listOf("en.demo" to 2, "en.other" to 1)
        merged.listedIn shouldBe mapOf("en.demo" to listOf("community", "mirror"), "en.other" to listOf("community"))
    }
}
