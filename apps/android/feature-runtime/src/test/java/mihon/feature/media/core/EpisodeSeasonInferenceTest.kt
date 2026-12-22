package mihon.feature.media.core

import io.kotest.matchers.collections.shouldHaveAtLeastSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldNotBeEmpty
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/episode-seasons`, as iOS and desktop check it. */
class EpisodeSeasonInferenceTest {

    private val fixture: JsonObject = generateSequence(File(System.getProperty("user.dir")).absoluteFile) {
        it.parentFile
    }
        .map { File(it, "contracts/fixtures/episode-seasons/cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    @Test
    fun `every fixture case`() {
        val cases = fixture["cases"]!!.jsonArray
        cases shouldHaveAtLeastSize 10
        cases.forEach { element ->
            val case = element.jsonObject
            val name = case["name"].string()
            name!!.shouldNotBeEmpty()
            val entries = case["episodes"]!!.jsonArray.map {
                val episode = it.jsonObject
                EpisodeSeasonInference.Entry(
                    title = episode["title"].string(),
                    number = episode["number"].double()!!,
                    season = episode["season"].double(),
                )
            }
            val expect = case["expect"]!!.jsonArray.map { it.double()!! }
            (name to EpisodeSeasonInference.seasons(entries)) shouldBe (name to expect)
        }
    }

    @Test
    fun `seasons read from names`() {
        fixture["seasonNamed"]!!.jsonArray.forEach { element ->
            val pair = element.jsonArray
            val name = pair[0].string()!!
            (name to EpisodeSeasonInference.seasonNamed(name)) shouldBe (name to pair[1].double())
        }
    }
}
