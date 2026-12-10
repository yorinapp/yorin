package yorin.account

import io.kotest.matchers.doubles.shouldBeGreaterThanOrEqual
import io.kotest.matchers.doubles.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test

class RealtimeProtocolTest {

    private val topic = RealtimeProtocol.nowPlayingTopic("USER-1")

    @Test
    fun `the socket url is wss with the key and protocol version`() {
        RealtimeProtocol.socketUrl("https://p.supabase.co/", "pk") shouldBe
            "wss://p.supabase.co/realtime/v1/websocket?apikey=pk&vsn=1.0.0"
        RealtimeProtocol.socketUrl("http://localhost:54321", "pk").startsWith("ws://localhost:54321/") shouldBe true
    }

    @Test
    fun `join is a private broadcast channel with the access token`() {
        topic shouldBe "realtime:now_playing:user-1"
        val frame = Json.parseToJsonElement(RealtimeProtocol.join(topic, "tok", 1)).jsonObject
        frame["event"]!!.jsonPrimitive.content shouldBe "phx_join"
        frame["topic"]!!.jsonPrimitive.content shouldBe topic
        frame["ref"]!!.jsonPrimitive.content shouldBe "1"
        frame["join_ref"]!!.jsonPrimitive.content shouldBe "1"
        val payload = frame["payload"]!!.jsonObject
        payload["access_token"]!!.jsonPrimitive.content shouldBe "tok"
        val config = payload["config"]!!.jsonObject
        config["private"]!!.jsonPrimitive.boolean shouldBe true
        config["broadcast"]!!.jsonObject["self"]!!.jsonPrimitive.boolean shouldBe false
    }

    @Test
    fun `heartbeat and token frames`() {
        val beat = Json.parseToJsonElement(RealtimeProtocol.heartbeat(7)).jsonObject
        beat["topic"]!!.jsonPrimitive.content shouldBe "phoenix"
        beat["event"]!!.jsonPrimitive.content shouldBe "heartbeat"
        beat["ref"]!!.jsonPrimitive.content shouldBe "7"
        val token = Json.parseToJsonElement(RealtimeProtocol.accessToken(topic, "t2", 8, 1)).jsonObject
        token["event"]!!.jsonPrimitive.content shouldBe "access_token"
        token["payload"]!!.jsonObject["access_token"]!!.jsonPrimitive.content shouldBe "t2"
        token["join_ref"]!!.jsonPrimitive.content shouldBe "1"
    }

    private fun frame(event: String, payload: String, topic: String = this.topic) =
        """{"topic":"$topic","event":"$event","payload":$payload,"ref":"1"}"""

    @Test
    fun `a join reply is joined, replies to heartbeats are not`() {
        RealtimeProtocol.decode(frame("phx_reply", """{"status":"ok","response":{}}"""), topic) shouldBe
            RealtimeEvent.Joined(true)
        RealtimeProtocol.decode(frame("phx_reply", """{"status":"error","response":{"reason":"x"}}"""), topic) shouldBe
            RealtimeEvent.Joined(false)
        RealtimeProtocol.decode(frame("phx_reply", """{"status":"ok"}""", "phoenix"), topic) shouldBe
            RealtimeEvent.Other
        RealtimeProtocol.decode(frame("phx_reply", """{"status":"ok"}"""), topic) shouldBe RealtimeEvent.Other
    }

    @Test
    fun `set and clear broadcasts`() {
        val set = RealtimeProtocol.decode(
            frame(
                "broadcast",
                """{"event":"set","payload":{"device_id":"AB","at":1234,"data":{"kind":"manga","state":"paused"}}}""",
            ),
            topic,
        )
        set.shouldBeInstanceOf<RealtimeEvent.NowPlayingSet>()
        set.row.deviceId shouldBe "ab"
        set.row.at shouldBe 1234
        RealtimeProtocol.decode(
            frame("broadcast", """{"event":"clear","payload":{"device_id":"AB"}}"""),
            topic,
        ) shouldBe
            RealtimeEvent.NowPlayingClear("ab")
        RealtimeProtocol.decode(frame("broadcast", """{"event":"other","payload":{}}"""), topic) shouldBe
            RealtimeEvent.Other
    }

    @Test
    fun `channel errors, other topics and garbage`() {
        RealtimeProtocol.decode(frame("phx_close", "{}"), topic) shouldBe RealtimeEvent.ChannelClosed
        RealtimeProtocol.decode(frame("phx_error", "{}"), topic) shouldBe RealtimeEvent.ChannelClosed
        RealtimeProtocol.decode(frame("phx_close", "{}", "realtime:other"), topic) shouldBe RealtimeEvent.Other
        RealtimeProtocol.decode("not json", topic) shouldBe RealtimeEvent.Other
    }

    @Test
    fun `backoff doubles to 30 s with a quarter of jitter`() {
        (0..7).map { RealtimeProtocol.backoffSeconds(it) } shouldBe listOf(1.0, 2.0, 4.0, 8.0, 16.0, 30.0, 30.0, 30.0)
        RealtimeProtocol.backoffSeconds(2, jitter = 1.0) shouldBeLessThanOrEqual 5.0
        RealtimeProtocol.backoffSeconds(2, jitter = -1.0) shouldBeGreaterThanOrEqual 4.0
    }
}
