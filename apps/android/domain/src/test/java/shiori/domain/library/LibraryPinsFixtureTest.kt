package shiori.domain.library

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.longOrNull
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/library/cases.json`: the same cases iOS and desktop run. */
class LibraryPinsFixtureTest {

    private val cases: JsonObject by lazy {
        val file = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
            .map { File(it, "contracts/fixtures/library/cases.json") }
            .first { it.isFile }
        Json.parseToJsonElement(file.readText()).jsonObject
    }

    private fun group(name: String) = cases[name]!!.jsonArray.map { it.jsonObject }

    private fun JsonObject.name() = this["name"]!!.jsonPrimitive.content

    private fun JsonObject.text(key: String): String? =
        (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull

    private fun JsonArray.texts() = map { it.jsonPrimitive.content }

    @Test
    fun pinnedFirst() {
        for (case in group("pinnedFirst")) {
            val items = case["items"]!!.jsonArray.map { it.jsonObject }
            val out = LibraryPins.pinnedFirst(items) { it["pinnedAt"]!!.jsonPrimitive.long }
            withClue(case.name()) { out.map { it.text("id") } shouldBe case["expect"]!!.jsonArray.texts() }
        }
    }

    @Test
    fun section() {
        for (pair in cases["section"]!!.jsonArray.map { it.jsonArray }) {
            val raw = (pair[0] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
            val expect = (pair[1] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
            withClue(raw.toString()) { MediaCategorySection.from(raw)?.value shouldBe expect }
        }
    }

    @Test
    fun categoriesIn() {
        for (case in group("categoriesIn")) {
            val categories = case["categories"]!!.jsonArray.map { it.jsonObject }
            val expect = case["expect"]!!.jsonObject
            for (library in MediaCategorySection.entries) {
                val out = MediaCategorySection.categoriesIn(categories, library) { it.text("section") }
                withClue("${case.name()} ${library.value}") {
                    out.map { it.text("name") } shouldBe expect[library.value]!!.jsonArray.texts()
                }
            }
        }
    }

    @Test
    fun restorePinnedAt() {
        for (case in group("restorePinnedAt")) {
            val local = case["local"]!!.jsonPrimitive.longOrNull
            withClue(case.name()) {
                LibraryPins.restored(local, case["backup"]!!.jsonPrimitive.long) shouldBe
                    case["expect"]!!.jsonPrimitive.long
            }
        }
    }

    @Test
    fun restoreSection() {
        for (case in group("restoreSection")) {
            val isNew = case["isNew"]!!.jsonPrimitive.content.toBoolean()
            withClue(case.name()) {
                MediaCategorySection.restored(case.text("local"), isNew, case.text("backup"))?.value shouldBe
                    case.text("expect")
            }
        }
    }
}
