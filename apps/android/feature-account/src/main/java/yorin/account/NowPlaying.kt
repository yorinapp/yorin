package yorin.account

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** A `now_playing` row as the REST read or a Realtime `set` gives it. [at] is the server's stamp, ms since epoch. */
data class NowPlayingRow(val deviceId: String, val data: JsonObject, val at: Long)

/** The record as the `data` JSON the contract defines, and back. */
object NowPlayingCodec {

    fun data(record: NowPlayingRecord): JsonObject = buildJsonObject {
        put("kind", record.kind.wire)
        put("itemKey", record.itemKey)
        put("title", record.title.orEmpty())
        record.cover?.takeIf(String::isNotEmpty)?.let { put("cover", it) }
        put("unitKey", record.unitKey)
        put("unitLabel", record.unitLabel.orEmpty())
        put("position", record.position)
        put("length", record.length)
        record.source?.let { put("source", origin(it)) }
        record.provider?.let { put("provider", origin(it)) }
        put("state", record.state.wire)
        put("at", record.at)
    }

    private fun origin(o: NowPlayingRecord.Origin) = buildJsonObject {
        put("id", o.id)
        put("name", o.name)
    }

    /** Null without the required fields or with an unknown kind or state; unknown fields are ignored. */
    fun record(row: NowPlayingRow, deviceName: String): NowPlayingRecord? {
        val d = row.data
        val kind = d.string("kind")?.let(NowPlayingRecord.Kind::of) ?: return null
        val state = d.string("state")?.let(NowPlayingRecord.State::of) ?: return null
        val itemKey = d.string("itemKey")?.takeIf(String::isNotEmpty) ?: return null
        val unitKey = d.string("unitKey")?.takeIf(String::isNotEmpty) ?: return null
        // The server's stamp wins over the device's own clock.
        val at = row.at.takeIf { it > 0 } ?: d.long("at").takeIf { it > 0 } ?: return null
        return NowPlayingRecord(
            deviceId = row.deviceId.lowercase(),
            deviceName = deviceName,
            kind = kind,
            itemKey = itemKey,
            unitKey = unitKey,
            position = maxOf(0, d.long("position")),
            length = maxOf(0, d.long("length")),
            state = state,
            at = at,
            title = d.string("title")?.takeIf(String::isNotEmpty),
            cover = d.string("cover")?.takeIf(String::isNotEmpty),
            unitLabel = d.string("unitLabel")?.takeIf(String::isNotEmpty),
            source = origin(d["source"]),
            provider = origin(d["provider"]),
        )
    }

    private fun origin(json: JsonElement?): NowPlayingRecord.Origin? {
        val o = json as? JsonObject ?: return null
        val id = o["id"].text() ?: return null
        return NowPlayingRecord.Origin(id, o.string("name").orEmpty())
    }

    /** The REST read `now_playing?select=device_id,data,at`: `at` is a timestamp string. */
    fun rows(json: JsonElement): List<NowPlayingRow> = (json as? JsonArray).orEmpty().mapNotNull { element ->
        val o = element as? JsonObject ?: return@mapNotNull null
        val id = o.string("device_id") ?: return@mapNotNull null
        val data = o["data"] as? JsonObject ?: return@mapNotNull null
        val at = o.string("at")?.let(IsoTime::parse) ?: (o["at"] as? JsonPrimitive)?.text()?.toLongOrNull() ?: 0
        NowPlayingRow(id.lowercase(), data, at)
    }
}
