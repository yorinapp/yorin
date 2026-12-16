package mihon.data.extension.host

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/extension-host/aniyomi-stremio.json`: Aniyomi extensions as Stremio add-ons. */
class AniyomiStremioFixturesTest {

    private val fixture = Json.parseToJsonElement(
        File(System.getProperty("yorin.extensionHost.fixtures"), "aniyomi-stremio.json").readText(),
    ).jsonObject

    private val JsonElement.str get() = jsonPrimitive.content

    /** A host answering `installed` with [installed] and every other call from [calls], in order. */
    private class FakeHost(private val installed: JsonElement, calls: JsonArray) {
        val left = calls.map { it.jsonObject }.toMutableList()

        fun call(method: String, args: String): String {
            if (method == "installed") return buildJsonObject { put("result", installed) }.toString()
            val next = left.removeFirstOrNull() ?: error("unexpected call $method $args")
            next["method"]!!.jsonPrimitive.content shouldBe method
            Json.parseToJsonElement(args) shouldBe next["args"]
            return JsonObject(next.filterKeys { it == "result" || it == "error" }).toString()
        }
    }

    @Test
    fun replies() {
        val cases = fixture["replies"]!!.jsonArray.map { it.jsonObject }
        cases.size shouldBe 23
        cases.forEach { case ->
            withClue(case["name"]!!.str) {
                val host = FakeHost(case["installed"]!!, case["calls"]!!.jsonArray)
                val query = (case["query"] as? JsonObject)?.mapValues { it.value.str }.orEmpty()
                val reply = AniyomiStremio(host::call).handle(case["path"]!!.str, query)
                val expect = case["expect"]!!.jsonObject
                reply.body shouldBe expect["body"]
                reply.status shouldBe expect["status"]!!.jsonPrimitive.int
                host.left shouldBe emptyList()
            }
        }
    }

    @Test
    fun ids() {
        val ids = fixture["ids"]!!.jsonObject
        ids["encode"]!!.jsonArray.map { it.jsonObject }.forEach { c ->
            withClue(c["name"]!!.str) {
                AniyomiStremio.encode(c["pkg"]!!.str, c["sourceId"]!!.str, c["url"]!!.str) shouldBe c["id"]!!.str
            }
        }
        ids["decode"]!!.jsonArray.map { it.jsonObject }.forEach { c ->
            withClue(c["name"]!!.str) {
                AniyomiStremio.decode(c["pkg"]!!.str, c["id"]!!.str) shouldBe
                    (c["expect"] as? JsonObject)?.let { it["sourceId"]!!.str to it["url"]!!.str }
            }
        }
    }

    @Test
    fun languages() {
        fixture["languages"]!!.jsonArray.map { it.jsonObject }.forEach { c ->
            withClue(c["label"]!!.str) {
                AniyomiStremio.languageCode(c["label"]!!.str) shouldBe c["code"]!!.str
            }
        }
    }

    @Test
    fun `skip to page`() {
        fixture["skip"]!!.jsonArray.map { it.jsonObject }.forEach { c ->
            withClue(c["name"]!!.str) {
                AniyomiStremio.page(c["skip"]!!.jsonPrimitive.int, c["firstPageSize"]!!.jsonPrimitive.int) shouldBe
                    c["page"]!!.jsonPrimitive.int
            }
        }
    }
}
