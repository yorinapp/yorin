package mihon.feature.media.cloudstream

import io.kotest.matchers.collections.shouldHaveAtLeastSize
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/cloudstream-anime`, as iOS and desktop check it. */
class CloudStreamModesTest {

    private val fixture: JsonObject = generateSequence(File(System.getProperty("user.dir")).absoluteFile) {
        it.parentFile
    }
        .map { File(it, "contracts/fixtures/cloudstream-anime/cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    private fun JsonElement?.string() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull

    private fun JsonElement?.int() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.intOrNull

    @Test
    fun `every modes case`() {
        val cases = fixture["modes"]!!.jsonArray
        cases shouldHaveAtLeastSize 10
        cases.forEach { element ->
            val case = element.jsonObject
            val types = (case["types"] as? JsonArray)?.map { it.jsonPrimitive.content }
            val expect = CloudStreamModes.Serves(
                anime = case["anime"]!!.jsonPrimitive.boolean,
                moviesTV = case["moviesTV"]!!.jsonPrimitive.boolean,
            )
            (case["name"].string() to CloudStreamModes.serves(types)) shouldBe (case["name"].string() to expect)
        }
    }

    @Test
    fun `every match case`() {
        val cases = fixture["matches"]!!.jsonArray
        cases shouldHaveAtLeastSize 10
        cases.forEach { element ->
            val case = element.jsonObject
            val candidates = case["candidates"]!!.jsonArray.map {
                val candidate = it.jsonObject
                CloudStreamAnimeMatch.Candidate(
                    id = candidate["id"].string()!!,
                    type = candidate["type"].string().orEmpty(),
                    name = candidate["name"].string().orEmpty(),
                    year = candidate["year"].int(),
                )
            }
            val found = CloudStreamAnimeMatch.best(
                titles = case["titles"]!!.jsonArray.map { it.jsonPrimitive.content },
                year = case["year"].int(),
                candidates = candidates,
            )
            (case["name"].string() to found?.id) shouldBe (case["name"].string() to case["expect"].string())
        }
    }

    @Test
    fun `the chosen extension is asked first`() {
        CloudStreamChoice.ordered(listOf("a", "b", "c"), "c") shouldBe listOf("c", "a", "b")
        CloudStreamChoice.ordered(listOf("a", "b"), "x") shouldBe listOf("x", "a", "b")
        CloudStreamChoice.ordered(listOf("a", "b"), null) shouldBe listOf("a", "b")
    }

    @Test
    fun `add-on types by key`() {
        val types = CloudStreamAddonTypes()
        types.setCompanion(
            listOf(
                CloudStreamRepo(
                    url = "https://example.org/repo.json",
                    extensions = listOf(
                        CloudStreamExtension("Anime1", installedVersion = 1, tvTypes = listOf("Anime", "OVA")),
                        CloudStreamExtension("Movies1", installedVersion = 1, tvTypes = listOf("Movie")),
                        CloudStreamExtension("NotInstalled", tvTypes = listOf("Anime")),
                    ),
                ),
            ),
        )
        types.set("yorin-server://1/", mapOf("yorin-server://1/Mixed" to listOf("Anime", "TvSeries")))
        types.modes("cloudstream-addon://Anime1") shouldBe CloudStreamModes.Serves(anime = true, moviesTV = false)
        types.modes("cloudstream-addon://Movies1") shouldBe CloudStreamModes.Serves(anime = false, moviesTV = true)
        types.modes("cloudstream-addon://NotInstalled") shouldBe null
        types.modes("yorin-server://1/Mixed") shouldBe CloudStreamModes.Serves(anime = true, moviesTV = true)
        types.modes("https://example.org/manifest.json") shouldBe null
        types.set("yorin-server://1/", emptyMap())
        types.modes("yorin-server://1/Mixed") shouldBe null
    }
}
