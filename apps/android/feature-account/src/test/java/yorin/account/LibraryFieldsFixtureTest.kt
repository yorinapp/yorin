package yorin.account

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/library/cases.json`, the sync groups, plus how rows compare with and without the fields. */
class LibraryFieldsFixtureTest {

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

    @Test
    fun syncPinnedAt() {
        for (case in group("syncPinnedAt")) {
            val favorite = case["favorite"]!!.jsonPrimitive.content.toBoolean()
            val local = case["local"]!!.jsonPrimitive.longOrNull
            val out = LibraryFields.pinnedAt(case["data"]!!.jsonObject, local, favorite)
            withClue(case.name()) { out shouldBe case["expect"]!!.jsonPrimitive.long }
        }
    }

    @Test
    fun syncSection() {
        for (case in group("syncSection")) {
            val change = LibraryFields.sectionChange(case["data"]!!.jsonObject)
            val out = if (change == null) LibraryFields.section(case.text("local")) else LibraryFields.section(change)
            withClue(case.name()) { out shouldBe case.text("expect") }
        }
    }

    @Test
    fun rowFields() {
        for (case in group("rowFields")) {
            val expect = case["expect"]!!.jsonObject
            val out = if (case.containsKey("pinnedAt")) {
                buildJsonObject {
                    put(
                        LibraryFields.PINNED_AT,
                        LibraryFields.pinnedAtValue(
                            case["pinnedAt"]!!.jsonPrimitive.long,
                            case["favorite"]!!.jsonPrimitive.content.toBoolean(),
                        ),
                    )
                }
            } else {
                buildJsonObject { put(LibraryFields.SECTION, LibraryFields.sectionValue(case.text("section"))) }
            }
            withClue(case.name()) { out shouldBe expect }
        }
    }

    private fun library(pin: Long?, favorite: Boolean = true) = buildJsonObject {
        put("favorite", favorite)
        put("categories", kotlinx.serialization.json.JsonArray(emptyList()))
        if (pin != null) put("pinned_at", pin)
    }

    private fun cloud(data: JsonObject, updatedAt: Long = 1_000) =
        SyncRow(SyncTable.LIBRARY, "manga:1:/a", "manga", data, updatedAt, false)

    @Test
    fun `a pin changes the fingerprint only when set`() {
        Rows.fingerprint(SyncTable.LIBRARY, "manga:1:/a", library(0)) shouldBe
            Rows.fingerprint(SyncTable.LIBRARY, "manga:1:/a", library(null))
        (
            Rows.fingerprint(SyncTable.LIBRARY, "manga:1:/a", library(5)) ==
                Rows.fingerprint(SyncTable.LIBRARY, "manga:1:/a", library(0))
            ) shouldBe false
    }

    @Test
    fun `pins compare, and a row without the field counts only when changed here later`() {
        Rows.differs(SyncTable.LIBRARY, "manga:1:/a", library(5), cloud(library(5))) shouldBe false
        Rows.differs(SyncTable.LIBRARY, "manga:1:/a", library(5), cloud(library(6))) shouldBe true
        Rows.differs(SyncTable.LIBRARY, "manga:1:/a", library(0), cloud(library(6))) shouldBe true
        Rows.differs(SyncTable.LIBRARY, "manga:1:/a", library(5), cloud(library(null))) shouldBe false
        Rows.differs(SyncTable.LIBRARY, "manga:1:/a", library(5), cloud(library(null)), newerHere = true) shouldBe true
        Rows.differs(SyncTable.LIBRARY, "manga:1:/a", library(0), cloud(library(null)), newerHere = true) shouldBe false
    }

    @Test
    fun `a winning row carries its pin into the change`() {
        val item = Keys.parseItem("manga:1:/a")!!
        Rows.libraryChange(item, 1, cloud(library(9)), emptyMap(), 0).pinnedAt shouldBe 9
        Rows.libraryChange(item, 1, cloud(library(null)), emptyMap(), 0).pinnedAt shouldBe null
        Rows.libraryChange(item, 1, cloud(library(9, favorite = false)), emptyMap(), 0).pinnedAt shouldBe 0
    }

    private fun category(section: String?) = buildJsonObject {
        put("name", "Seasonal")
        put("order", 0)
        put("kind", "media")
        if (section != null) put("section", section)
    }

    @Test
    fun `media category sections compare like pins`() {
        fun row(data: JsonObject) = SyncRow(SyncTable.CATEGORIES, "media:seasonal", null, data, 1_000, false)
        Rows.differs(SyncTable.CATEGORIES, "media:seasonal", category("anime"), row(category("anime"))) shouldBe false
        Rows.differs(SyncTable.CATEGORIES, "media:seasonal", category("anime"), row(category(""))) shouldBe true
        Rows.differs(SyncTable.CATEGORIES, "media:seasonal", category(""), row(category(null))) shouldBe false
        Rows.differs(SyncTable.CATEGORIES, "media:seasonal", category("anime"), row(category(null))) shouldBe false
        Rows.differs(SyncTable.CATEGORIES, "media:seasonal", category("anime"), row(category(null)), true) shouldBe
            true
        Rows.fingerprint(SyncTable.CATEGORIES, "media:seasonal", category("")) shouldBe
            Rows.fingerprint(SyncTable.CATEGORIES, "media:seasonal", category(null))
    }
}
