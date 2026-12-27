package mihon.feature.media.seanime

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import mihon.feature.media.runtime.mediaJson
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** What a Seanime extension is (`__seanimeShim.parseManifest`): [MANGA], [STREAM] and [TORRENT] providers run here. */
enum class SeanimeKind(val raw: String) {
    MANGA("manga"),
    STREAM("stream"),
    TORRENT("torrent"),
    PLUGIN("plugin"),
    UNKNOWN("unknown"),
    ;

    companion object {
        fun of(raw: String?) = entries.firstOrNull { it.raw == raw } ?: UNKNOWN
    }
}

/** A Seanime extension manifest as the shim read it; [text] is the manifest file, [raw] the shim's reading. */
class SeanimeManifest(val text: String, val raw: JsonObject) {
    val id: String get() = string("id").orEmpty()
    val name: String get() = string("name") ?: id
    val version: String get() = string("version") ?: "0"
    val kind: SeanimeKind get() = SeanimeKind.of(string("kind"))
    val lang: String get() = string("lang") ?: "en"
    val icon: String? get() = string("icon")
    val website: String? get() = string("website")
    val nsfw: Boolean get() = (raw["nsfw"] as? JsonPrimitive)?.booleanOrNull == true
    val supported: Boolean get() = (raw["supported"] as? JsonPrimitive)?.booleanOrNull == true

    /** In words, when [supported] is false (a plugin, a Go extension, TypeScript). */
    val reason: String? get() = string("reason")
    val hasPayload: Boolean get() = (raw["hasPayload"] as? JsonPrimitive)?.booleanOrNull == true
    val payloadUrl: String? get() = string("payloadUrl")
    val settings get() = mihon.feature.media.runtime.MediaSettingDef.list(raw["settings"])

    /** The inline `payload` of the manifest, when it has one. */
    val inlinePayload: String? get() = (mediaJson.parseToJsonElement(text) as? JsonObject)?.get("payload")
        ?.let { it as? JsonPrimitive }?.takeIf { it.isString }?.contentOrNull

    /** The entry JSON `__seanimeShim.load` takes: the manifest and where it came from. */
    fun entry(manifestUrl: String): JsonObject = JsonObject(
        mapOf(
            "manifest" to mediaJson.parseToJsonElement(text),
            "manifestUrl" to JsonPrimitive(manifestUrl),
        ),
    )

    /** The same, as the description [mihon.feature.media.hayase.HayaseExtension] reads for a torrent provider. */
    fun torrentExtension() = mihon.feature.media.hayase.HayaseExtension(
        JsonObject(
            raw + mapOf(
                "kind" to JsonPrimitive("torrent"),
                "supported" to JsonPrimitive(true),
            ),
        ),
    )

    private fun string(key: String) = (raw[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    companion object {
        fun from(text: String, json: String): SeanimeManifest =
            SeanimeManifest(text, mediaJson.parseToJsonElement(json) as? JsonObject ?: JsonObject(emptyMap()))
    }
}

/** Where the rows of a Seanime marketplace, which are summaries, lead. */
object SeanimeRows {
    private val codeKeys = listOf("manifestURI", "payloadURI", "payload")

    /** A row with no address (a broken one in a real list) is left out, not the whole list. */
    fun hasAddress(row: JsonObject): Boolean = codeKeys.any { !row.text(it).isNullOrEmpty() }

    /** The manifest a summary row has to fetch before it installs, or null when it carries its code already. */
    fun ownManifest(row: JsonObject, address: String): String? {
        if (!row.text("payload").isNullOrEmpty() || "payloadURI" in row) return null
        val link = row.text("manifestURI")?.takeIf { it.isNotEmpty() } ?: return null
        return address.toHttpUrlOrNull()?.resolve(link)?.toString()
    }

    private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
}
