package yorin.account

import io.kotest.assertions.withClue
import io.kotest.matchers.ints.shouldBeGreaterThanOrEqual
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File

class SetupFixturesTest {

    private val dir: File by lazy {
        generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
            .map { File(it, "contracts/fixtures/sync") }
            .first { it.isDirectory }
    }

    private fun load(name: String) = Json.parseToJsonElement(File(dir, name).readText()).jsonObject

    private fun JsonObject.text(key: String) = this[key]!!.jsonPrimitive.content

    private fun item(o: JsonObject): SetupItem = when (o.text("kind")) {
        "repo" -> SetupItem.Repo(o.text("format"), o.text("url"))
        "ext" -> SetupItem.Ext(o.text("format"), o.text("pkg"))
        "media" -> SetupItem.Media(o.text("repo_url"), o.text("id"))
        "plugin" -> SetupItem.Plugin(o.text("format"), o.text("id"))
        "nuvio" -> SetupItem.Nuvio(o.text("repo_url"), o.text("id"))
        "addon" -> SetupItem.Addon(o.text("format"), o.text("url"))
        "server" -> SetupItem.Server(o.text("server"), o.text("url"), o.text("user"))
        "source" -> SetupItem.Source(o.text("source_id"))
        "langs" -> SetupItem.Langs
        else -> error("kind")
    }

    @Test
    fun `keys, normalisation, invalid and unknown`() {
        val d = load("setup-keys.json")
        d.getValue("normalize").jsonArray.size shouldBeGreaterThanOrEqual 20
        for (c in d.getValue("normalize").jsonArray.map { it.jsonObject }) {
            val expect = c["expect"]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content
            withClue(c.text("name")) { SetupKeys.normalize(c.text("input")) shouldBe expect }
        }
        for (c in d.getValue("keys").jsonArray.map { it.jsonObject }) {
            withClue(c.text("name")) {
                val key = c.text("key")
                SetupKeys.key(item(c.getValue("item").jsonObject)) shouldBe key
                val parsed = SetupKeys.parse(key)
                parsed shouldBe item(c.getValue("parsed").jsonObject)
                SetupKeys.key(parsed!!) shouldBe key
            }
        }
        for (c in d.getValue("invalid").jsonArray.map { it.jsonObject }) {
            withClue(c.text("name")) { SetupKeys.parse(c.text("key")) shouldBe null }
        }
        for (c in d.getValue("unknown").jsonArray.map { it.jsonObject }) {
            withClue(c.text("name")) { SetupKeys.parse(c.text("key")) shouldBe SetupItem.Unknown(c.text("kind")) }
        }
    }

    @Test
    fun `every setup merge case`() {
        val cases = load("setup-merge-cases.json").getValue("cases") as JsonArray
        cases.size shouldBeGreaterThanOrEqual 20
        for (case in cases.map { it.jsonObject }) {
            fun row(key: String) = (case[key] as? JsonObject)?.let { SyncRow.fromWire(SyncTable.SETUP, it) }
            val first = case["first_sync"]?.jsonPrimitive?.content == "true"
            val restamp = case["restamp"]?.jsonPrimitive?.content == "true"
            val r = SetupMerge.resolve(row("local"), row("incoming")!!, first)
            withClue(case.text("name")) {
                (if (r.takeIncoming) "incoming" else "local") shouldBe case.text("expect")
                r.restamp shouldBe restamp
            }
        }
    }

    private fun reasons(a: JsonArray?) =
        a.orEmpty().map { it.jsonObject }.map { PlanReason(it.text("key"), it.text("reason")) }

    private fun keys(a: JsonArray?) = a.orEmpty().map { it.jsonPrimitive.content }

    @Test
    fun `every setup plan case`() {
        val cases = load("setup-plan-cases.json").getValue("cases") as JsonArray
        cases.size shouldBeGreaterThanOrEqual 10
        for (case in cases.map { it.jsonObject }) {
            val p = case.getValue("platform").jsonObject
            val l = case.getValue("local").jsonObject
            val rows = case.getValue("rows").jsonArray.map { it.jsonObject }.map {
                PlanRow(
                    it.text("setup_key"),
                    it.text("kind"),
                    it["data"] as? JsonObject ?: JsonObject(emptyMap()),
                    it["deleted"]?.jsonPrimitive?.content == "true",
                )
            }
            val got = SetupPlanner.plan(
                rows,
                PlanLocal(keys(l["installed"] as? JsonArray).toSet(), keys(l["sources"] as? JsonArray).toSet()),
                PlanPlatform(p.text("os"), p["installer"]?.jsonPrimitive?.content),
            )
            val e = case.getValue("expect").jsonObject
            withClue(case.text("name")) {
                got shouldBe SetupPlan(
                    keys(e["install"] as? JsonArray),
                    keys(e["update"] as? JsonArray),
                    keys(e["remove"] as? JsonArray),
                    reasons(e["needsUser"] as? JsonArray),
                    reasons(e["unavailable"] as? JsonArray),
                    reasons(e["failed"] as? JsonArray),
                    keys(e["later"] as? JsonArray),
                )
            }
        }
    }
}
