package yorin.account

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What a Supabase Realtime socket says to us, after [RealtimeProtocol.decode]. */
sealed interface RealtimeEvent {
    /** `phx_reply` to the join: the channel is open ([ok]) or refused. */
    data class Joined(val ok: Boolean) : RealtimeEvent

    /** A `set` broadcast: a device wrote its now-playing row. */
    data class NowPlayingSet(val row: NowPlayingRow) : RealtimeEvent

    /** A `clear` broadcast: a device's row was deleted. */
    data class NowPlayingClear(val deviceId: String) : RealtimeEvent

    /** `phx_error` or `phx_close` on the channel. */
    data object ChannelClosed : RealtimeEvent

    /** The socket dropped or could not connect; the client retries with backoff. */
    data object Disconnected : RealtimeEvent

    /** Heartbeat and token replies, other topics, anything else. */
    data object Other : RealtimeEvent
}

/**
 * The Phoenix channel protocol (vsn 1.0.0: one JSON object per frame) as Supabase Realtime speaks it, as pure encode
 * and decode functions. Tokens only ever go into frames, never into logs or errors.
 */
object RealtimeProtocol {
    const val HEARTBEAT_MS = 25_000L

    /** `<supabase url>/realtime/v1/websocket?apikey=<key>&vsn=1.0.0` over wss (ws for an http base). */
    fun socketUrl(base: String, key: String): String {
        val trimmed = base.trimEnd('/')
        val ws = when {
            trimmed.startsWith("https://") -> "wss://" + trimmed.removePrefix("https://")
            trimmed.startsWith("http://") -> "ws://" + trimmed.removePrefix("http://")
            else -> trimmed
        }
        return "$ws/realtime/v1/websocket?apikey=${java.net.URLEncoder.encode(key, "UTF-8")}&vsn=1.0.0"
    }

    fun nowPlayingTopic(userId: String) = "realtime:now_playing:${userId.lowercase()}"

    fun join(topic: String, accessToken: String, ref: Int): String = encode(
        topic,
        "phx_join",
        ref,
        joinRef = ref,
        payload = buildJsonObject {
            put(
                "config",
                buildJsonObject {
                    put("broadcast", buildJsonObject { put("self", false) })
                    put("presence", buildJsonObject { put("enabled", false) })
                    put("private", true)
                },
            )
            put("access_token", accessToken)
        },
    )

    fun heartbeat(ref: Int): String = encode(
        "phoenix",
        "heartbeat",
        ref,
        joinRef = null,
        payload = JsonObject(emptyMap()),
    )

    /** Sent when the access token was refreshed, so the channel keeps authorising. */
    fun accessToken(topic: String, token: String, ref: Int, joinRef: Int?): String =
        encode(topic, "access_token", ref, joinRef, buildJsonObject { put("access_token", token) })

    fun leave(topic: String, ref: Int, joinRef: Int?): String =
        encode(topic, "phx_leave", ref, joinRef, JsonObject(emptyMap()))

    private fun encode(topic: String, event: String, ref: Int, joinRef: Int?, payload: JsonObject): String =
        buildJsonObject {
            put("topic", topic)
            put("event", event)
            put("payload", payload)
            put("ref", ref.toString())
            if (joinRef != null) put("join_ref", joinRef.toString())
        }.toString()

    /** One incoming frame for [topic]; frames for other topics, malformed frames and unknown broadcasts are Other. */
    fun decode(text: String, topic: String): RealtimeEvent {
        val frame =
            runCatching { Json.parseToJsonElement(text) }.getOrNull() as? JsonObject ?: return RealtimeEvent.Other
        if (frame.string("topic") != topic) return RealtimeEvent.Other
        val payload = frame["payload"] as? JsonObject ?: JsonObject(emptyMap())
        return when (frame.string("event")) {
            // Heartbeat and token replies come on other refs; the join reply carries the channel's `response`.
            "phx_reply" -> if (payload["response"] is JsonObject || payload.string("status") == "error") {
                RealtimeEvent.Joined(payload.string("status") == "ok")
            } else {
                RealtimeEvent.Other
            }
            "phx_error", "phx_close" -> RealtimeEvent.ChannelClosed
            "broadcast" -> broadcast(payload)
            else -> RealtimeEvent.Other
        }
    }

    private fun broadcast(payload: JsonObject): RealtimeEvent {
        val inner = payload["payload"] as? JsonObject ?: JsonObject(emptyMap())
        return when (payload.string("event")) {
            "set" -> {
                val id = inner.string("device_id") ?: return RealtimeEvent.Other
                val data = inner["data"] as? JsonObject ?: return RealtimeEvent.Other
                val at = inner.long("at").takeIf { it > 0 } ?: data.long("at")
                RealtimeEvent.NowPlayingSet(NowPlayingRow(id.lowercase(), data, at))
            }
            "clear" -> inner.string("device_id")?.let { RealtimeEvent.NowPlayingClear(it.lowercase()) }
                ?: RealtimeEvent.Other
            else -> RealtimeEvent.Other
        }
    }

    /** Seconds before reconnect number [attempt] (0 is the first retry): 1, 2, 4 ... capped at 30, plus up to a quarter. */
    fun backoffSeconds(attempt: Int, jitter: Double = 0.0): Double {
        val base = minOf(30.0, (1 shl minOf(maxOf(attempt, 0), 5)).toDouble())
        return base * (1 + 0.25 * jitter.coerceIn(0.0, 1.0))
    }
}
