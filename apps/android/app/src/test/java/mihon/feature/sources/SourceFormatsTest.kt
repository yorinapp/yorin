package mihon.feature.sources

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/sources/format-links.json`: `detectFormat` and the Android status column. */
class SourceFormatsTest {

    private val spec = Json.parseToJsonElement(
        File(System.getProperty("yorin.sourcesFixtures")!!, "format-links.json").readText(),
    ).jsonObject

    @Test
    fun `detectFormat runs every case`() {
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
        cases.isNotEmpty() shouldBe true
        for (case in cases) {
            val expect = case["expect"]!!.jsonObject
            withClue(case["name"]!!.jsonPrimitive.content) {
                val got = SourceLinks.detectFormat(
                    case["url"]!!.jsonPrimitive.content,
                    case["fetched"]?.jsonPrimitive?.contentOrNull,
                )
                got.format shouldBe expect["format"]?.jsonPrimitive?.contentOrNull
                got.repoUrl shouldBe expect["repoUrl"]?.jsonPrimitive?.contentOrNull
                expect["via"]?.jsonPrimitive?.contentOrNull?.let { got.via shouldBe it }
            }
        }
    }

    @Test
    fun `the status table is the android column of the shared one`() {
        val formats = spec["formats"]!!.jsonObject
        SourceFormats.all.map { it.id }.toSet() shouldBe formats.keys
        for ((id, format) in formats) {
            val shared = format.jsonObject
            val status = shared["status"]!!.jsonObject["android"]!!.jsonPrimitive.content
            withClue(id) {
                SourceFormats.of(id)!!.status.name.lowercase() shouldBe status
                SourceFormats.of(id)!!.message shouldBe shared["message"]!!.jsonPrimitive.content
            }
        }
    }

    @Test
    fun `a format that does not run here is refused in words and one that does is not`() {
        SourceFormats.refusal("echo") shouldBe "Needs a music player, not in Yorin yet"
        SourceFormats.refusal("sora") shouldBe null
        SourceFormats.refusal("hayase") shouldBe null
        for (id in listOf("paperback", "mana", "suwatte", "seanime", "ireader", "kotatsu", "shosetsu")) {
            SourceFormats.refusal(id) shouldBe null
        }
        SourceFormats.refusal("tsundoku") shouldBe null
        SourceFormats.refusal(null) shouldBe null
    }

    @Test
    fun `a hayase deep link reads like the manifest address`() {
        SourceLinks.normalize("hayase://extension?url=https%3A%2F%2Fexample.test%2Frepo%2Fmanifest.json") shouldBe
            "https://example.test/repo/manifest.json"
        SourceLinks.looksLikeLink("hayase://extension?url=https%3A%2F%2Fexample.test%2Fm.json") shouldBe true
    }
}
