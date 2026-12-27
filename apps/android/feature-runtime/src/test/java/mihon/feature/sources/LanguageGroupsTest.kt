package mihon.feature.sources

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/sources/language-groups.json`. */
class LanguageGroupsTest {

    private val fixture = Json.parseToJsonElement(
        File(System.getProperty("yorin.sourcesFixtures"), "language-groups.json").readText(),
    ).jsonObject

    private data class Source(val id: String, val name: String, val lang: String, val repo: String, val pkg: String?)

    private fun JsonElement.text() = jsonPrimitive.content
    private fun JsonElement.texts() = jsonArray.map { it.text() }

    private fun sources(case: JsonObject) = case.getValue("sources").jsonArray.map { it.jsonObject }.map {
        Source(
            it.getValue("id").text(),
            it.getValue("name").text(),
            it.getValue("lang").text(),
            it.getValue("repository").text(),
            it["package"]?.text(),
        )
    }

    private fun cases(key: String) = fixture.getValue(key).jsonArray

    @Test
    fun `strips only the suffix saying the source's own language`() {
        cases("strip").map { it.texts() }.forEach { (name, lang, expect) ->
            LanguageGroups.strip(name, lang) shouldBe expect
        }
    }

    @Test
    fun `groups by package or repository and name`() {
        cases("group").map { it.jsonObject }.forEach { case ->
            val groups = LanguageGroups.group(sources(case), { it.name }, { it.lang }, { it.repo }, { it.pkg })
            val expect = case.getValue("expect").jsonArray.map { it.jsonObject }
            groups.map { Triple(it.id, it.name, it.members.map(Source::id)) } shouldBe expect.map {
                Triple(it.getValue("id").text(), it.getValue("name").text(), it.getValue("ids").texts())
            }
        }
    }

    @Test
    fun `chooses what shows and what opens`() {
        cases("choose").map { it.jsonObject }.forEach { case ->
            val last = case.getValue("lastUsed").takeIf { it != JsonNull }?.text()
            val chosen = LanguageGroups.choose(
                sources(case),
                { it.lang },
                case.getValue("languages").texts(),
                case.getValue("showEvery").jsonPrimitive.boolean,
                last,
            )
            val expect = case.getValue("expect").jsonObject
            val visible = chosen.visible.map { LanguageGroups.code(it.lang) }
            visible shouldBe expect.getValue("visible").texts()
            chosen.opens?.let { LanguageGroups.code(it.lang) } shouldBe
                (expect.getValue("opens") as? kotlinx.serialization.json.JsonPrimitive)?.contentOrNull
            chosen.hidden shouldBe expect.getValue("hidden").jsonPrimitive.int
            (expect["rowDetail"] as? JsonObject)?.get("languages")?.let {
                visible.size shouldBe it.jsonPrimitive.int
            }
        }
    }

    @Test
    fun `a pick row names up to two languages`() {
        cases("pickDetail").map { it.jsonArray }.forEach { (codes, expect) ->
            val names = (expect.jsonObject["names"] as? JsonArray)?.map { it.text() }
            LanguageGroups.pickNames(codes.texts()) shouldBe names
        }
    }

    @Test
    fun `keeps the order another device sent`() {
        LanguageGroups.ordered(setOf("all", "en", "ja", "fr"), "ja,en,de", "fr") shouldBe
            listOf("ja", "en", "fr", "all")
    }
}
