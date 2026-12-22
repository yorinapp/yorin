package mihon.feature.novels

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import org.junit.jupiter.api.Test

class NovelFiltersTest {

    private val declared = buildJsonObject {
        putJsonObject("genre") {
            put("type", "Picker")
            put("label", "Genre")
            put("value", "all")
            putJsonArray("options") {
                add(
                    buildJsonObject {
                        put("label", "All")
                        put("value", "all")
                    },
                )
                add(
                    buildJsonObject {
                        put("label", "Fantasy")
                        put("value", "fantasy")
                    },
                )
            }
        }
        putJsonObject("tags") {
            put("type", "XCheckbox")
            put("label", "Tags")
        }
        putJsonObject("terms") {
            put("type", "MultiText")
        }
        putJsonObject("query") {
            put("type", "Text")
        }
    }

    @Test
    fun `definitions skip types the sheet cannot show and sort by key`() {
        val definitions = NovelFilters.definitions(declared)
        definitions.map { it.key } shouldBe listOf("genre", "query", "tags")
        definitions[0].options.map { it.value } shouldBe listOf("all", "fantasy")
        definitions[0].defaultValue shouldBe JsonPrimitive("all")
        definitions[1].defaultValue shouldBe JsonPrimitive("")
    }

    @Test
    fun `only values that differ from the defaults are sent`() {
        val definitions = NovelFilters.definitions(declared)
        val sent = NovelFilters.changed(
            mapOf("genre" to JsonPrimitive("fantasy"), "query" to JsonPrimitive("")),
            definitions,
        )
        sent.keys shouldBe setOf("genre")
        sent.getValue("genre").toString() shouldBe """{"type":"Picker","value":"fantasy"}"""
    }
}
