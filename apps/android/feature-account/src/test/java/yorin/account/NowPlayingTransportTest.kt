package yorin.account

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.jupiter.api.Test

class NowPlayingTransportTest {

    private val record = NowPlayingRecord(
        deviceId = "dev-1",
        deviceName = "Phone",
        kind = NowPlayingRecord.Kind.MEDIA,
        itemKey = "media:7:series/tt1",
        unitKey = "ep:1:4",
        position = 1_421_000,
        length = 1_450_000,
        state = NowPlayingRecord.State.PLAYING,
        at = 5_000,
        title = "Frieren",
        cover = "https://x/c.jpg",
        unitLabel = "S1 E4",
        source = NowPlayingRecord.Origin("7", "Cinemeta"),
        provider = NowPlayingRecord.Origin("p", "Torrentio"),
    )

    @Test
    fun `the record survives the data JSON and the server stamp wins`() {
        val data = NowPlayingCodec.data(record)
        data["state"]!!.jsonPrimitive.content shouldBe "playing"
        data["position"]!!.jsonPrimitive.content shouldBe "1421000"
        val back = NowPlayingCodec.record(NowPlayingRow("DEV-1", data, at = 9_000), "Phone")!!
        back shouldBe record.copy(at = 9_000)
    }

    @Test
    fun `records without required fields or with unknown kinds are dropped`() {
        val good = NowPlayingCodec.data(record)
        for (key in listOf("kind", "itemKey", "unitKey", "state")) {
            val without = JsonObject(good.filterKeys { it != key })
            NowPlayingCodec.record(NowPlayingRow("d", without, 1), "x") shouldBe null
        }
        val unknown = buildJsonObject {
            good.forEach { (k, v) -> if (k != "kind") put(k, v) }
            put("kind", "podcast")
        }
        NowPlayingCodec.record(NowPlayingRow("d", unknown, 1), "x") shouldBe null
    }

    @Test
    fun `a REST read parses timestamps and skips malformed rows`() {
        val json = Json.parseToJsonElement(
            """[{"device_id":"AB","data":{"kind":"manga","itemKey":"manga:1:/m","unitKey":"ch:/c","state":"paused"},
                "at":"2026-12-08T10:00:00.500+00:00"},{"device_id":"cd"},{"data":{}}]""",
        )
        val rows = NowPlayingCodec.rows(json)
        rows.size shouldBe 1
        rows[0].deviceId shouldBe "ab"
        rows[0].at shouldBe java.time.Instant.parse("2026-12-08T10:00:00.500Z").toEpochMilli()
    }

    @Test
    fun `set, clear and read go to the RPCs and the table with the user's token`() = runBlocking {
        val server = FakeServer { seen -> if (seen.method == "GET") 200 to "[]" else 200 to "" }
        val api = server.api()
        api.nowPlayingSet("tok", "DEV-1", record)
        api.nowPlayingClear("tok", "DEV-1")
        api.nowPlaying("tok") shouldBe emptyList()
        server.requests.map { it.url.substringAfter(".co") } shouldBe listOf(
            "/rest/v1/rpc/now_playing_set",
            "/rest/v1/rpc/now_playing_clear",
            "/rest/v1/now_playing?select=device_id,data,at",
        )
        server.requests.all { it.headers["authorization"] == "Bearer tok" } shouldBe true
        val set = server.requests[0].body.jsonObject
        set["p_device"]!!.jsonPrimitive.content shouldBe "dev-1"
        set["p_data"]!!.jsonObject["unitKey"]!!.jsonPrimitive.content shouldBe "ep:1:4"
        server.requests[1].body.jsonObject["p_device"]!!.jsonPrimitive.content shouldBe "dev-1"
    }
}
