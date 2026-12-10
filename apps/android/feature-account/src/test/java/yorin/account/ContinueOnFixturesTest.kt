package yorin.account

import io.kotest.assertions.withClue
import io.kotest.matchers.ints.shouldBeGreaterThanOrEqual
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Test
import java.io.File

class ContinueOnFixturesTest {

    /** `continueOn` in `docs/media-fixtures/logic-cases.json`, a copy of the monorepo's `contracts/fixtures`. */
    private val group: JsonObject by lazy {
        val file = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
            .map { File(it, "docs/media-fixtures/logic-cases.json") }
            .first { it.isFile }
        Json.parseToJsonElement(file.readText()).jsonObject["continueOn"]!!.jsonObject
    }

    private fun JsonElement.objects() = jsonArray.map { it.jsonObject }

    private fun JsonObject.string(key: String) = get(key)!!.jsonPrimitive.content

    private fun JsonObject.long(key: String) = get(key)!!.jsonPrimitive.long

    private fun record(o: JsonObject) = NowPlayingRecord(
        deviceId = o.string("deviceId"),
        deviceName = o.string("deviceName"),
        kind = NowPlayingRecord.Kind.of(o.string("kind"))!!,
        itemKey = o.string("itemKey"),
        unitKey = o.string("unitKey"),
        position = o.long("position"),
        length = o.long("length"),
        state = NowPlayingRecord.State.of(o.string("state"))!!,
        at = o.long("at"),
    )

    @Test
    fun `every pick case of the contract`() {
        val cases = group["pick"]!!.objects()
        cases.size shouldBeGreaterThanOrEqual 20
        for (case in cases) {
            val now = case.long("now")
            val cards = ContinueOn.pick(
                records = case["records"]!!.objects().map(::record),
                thisDeviceId = case.string("thisDevice"),
                nowMs = now,
                localProgress = case["localProgress"]!!.objects().map {
                    ContinueOnLocalProgress(
                        itemKey = it.string("itemKey"),
                        unitKey = it.string("unitKey"),
                        position = it.long("position"),
                        updatedAt = it.long("updatedAt"),
                    )
                },
                dismissed = case["dismissed"]!!.objects()
                    .map { ContinueOnDismissal(it.string("deviceId"), it.long("at")) }
                    .toSet(),
            )
            val got = cards.map {
                listOf(it.deviceId, it.record.state.wire, it.record.unitKey, it.position(now).toString())
            }
            val want = case["expect"]!!.objects().map {
                listOf(it.string("deviceId"), it.string("state"), it.string("unitKey"), it.long("position").toString())
            }
            withClue(case.string("name")) { got shouldBe want }
        }
    }

    @Test
    fun `every estimate case of the contract`() {
        val cases = group["estimate"]!!.objects()
        cases.size shouldBeGreaterThanOrEqual 6
        for (case in cases) {
            withClue(case.string("name")) {
                val record = record(case["record"]!!.jsonObject)
                ContinueOn.estimatedPosition(record, case.long("now")) shouldBe case.long("expect")
            }
        }
    }
}
