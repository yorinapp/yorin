package mihon.feature.contributors

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

class ContributorsTest {

    private fun entry(id: String, platform: String, since: String, extra: String = "") =
        """{"id":"$id","name":"$id","handle":"$id","platform":"$platform","url":null,"since":"$since",
        "contributions":[{"text":"t","kind":"${if (platform == "github") "code" else "idea"}"}]$extra}"""

    private fun doc(vararg entries: String, version: Int = 1) =
        """{"version":$version,"contributors":[${entries.joinToString(",")}]}"""

    @Test
    fun `shared fixture cases`() {
        val file = File(System.getProperty("yorin.contributors.json")).parentFile
            .resolve("fixtures/contributors/cases.json")
        val cases = Json.parseToJsonElement(file.readText()).jsonObject.getValue("cases").jsonArray
        cases.forEach { case ->
            val c = case.jsonObject
            val name = c.getValue("name").jsonPrimitive.content
            val got = Contributors.parse(c.getValue("input").toString())
            val expect = c.getValue("expect")
            if (expect is JsonNull) {
                withClue(name) { got shouldBe null }
                return@forEach
            }
            val e = expect.jsonObject
            got!!
            withClue(name) {
                got.code.map { it.id } shouldBe e.getValue("code").jsonArray.map { it.jsonPrimitive.content }
                got.ideas.map { it.id } shouldBe e.getValue("ideas").jsonArray.map { it.jsonPrimitive.content }
                val all = got.code + got.ideas
                fun check(key: String, value: (Contributor) -> String?) =
                    e[key]?.jsonObject?.forEach { (id, v) ->
                        value(all.first { it.id == id }) shouldBe v.jsonPrimitive.contentOrNull
                    }
                check("platforms") { it.platform.name.lowercase() }
                check("urls") { it.url }
                check("avatars") { it.avatar }
                e["credit"]?.jsonObject?.forEach { (feature, id) ->
                    got.credit(feature)?.id shouldBe id.jsonPrimitive.contentOrNull
                }
            }
        }
    }

    @Test
    fun `groups Code then ideas, oldest first`() {
        val got = Contributors.parse(
            doc(
                entry("c2", "github", "2026-03-01"),
                entry("i1", "reddit", "2026-01-01"),
                entry("c1", "github", "2026-02-01"),
                entry("i0", "discord", "2025-12-01"),
            ),
        )!!
        got.code.map { it.id } shouldBe listOf("c1", "c2")
        got.ideas.map { it.id } shouldBe listOf("i0", "i1")
    }

    @Test
    fun `unknown platform becomes other and entries without id or name are dropped`() {
        val got = Contributors.parse(
            doc(entry("a", "mastodon", "2026-01-01"), """{"name":"no id","platform":"github"}""", """{"id":"x"}"""),
        )!!
        got.ideas.single().platform shouldBe Platform.OTHER
        got.code shouldBe emptyList()
    }

    @Test
    fun `rejects other versions and bad json`() {
        Contributors.parse(doc(version = 2)) shouldBe null
        Contributors.parse("nope") shouldBe null
    }

    @Test
    fun `contracts file parses`() {
        val got = Contributors.parse(File(System.getProperty("yorin.contributors.json")).readText())!!
        val person = got.ideas.first { it.id == "least-magician" }
        person.contributions.single().feature shouldBe "discord-presence"
        person.platform shouldBe Platform.REDDIT
    }
}
