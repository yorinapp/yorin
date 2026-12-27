package mihon.feature.media.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

/** `contracts/fixtures/playback/resume-source.json` (a copy in the test resources). */
class ResumeSourceTest {
    private val root: JsonObject = Json.parseToJsonElement(
        requireNotNull(javaClass.getResource("/playback/resume-source.json")).readText(),
    ).jsonObject

    private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content

    @Test
    fun `metadata-only names`() {
        for (case in root["isMetadataOnly"] as JsonArray) {
            val obj = case.jsonObject
            assertEquals(
                (obj["metadataOnly"] as JsonPrimitive).boolean,
                ResumeSource.isMetadataOnly(obj["name"].text()),
                obj["name"].text(),
            )
        }
    }

    @Test
    fun `decide`() {
        for (case in root["decide"] as JsonArray) {
            val obj = case.jsonObject
            val expected = when (obj["action"].text()) {
                "playFrom" -> ResumeSource.Decision.PlayFrom(obj["source"].text()!!)
                "ask" -> ResumeSource.Decision.Ask
                else -> ResumeSource.Decision.PlayBest
            }
            assertEquals(
                expected,
                ResumeSource.decide(obj["origin"].text(), obj["played"].text(), obj["picked"].text()),
                obj["name"].text(),
            )
        }
    }
}
