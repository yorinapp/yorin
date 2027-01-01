package mihon.feature.media.hayase

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.StreamContainer
import mihon.feature.media.core.StreamKind
import mihon.feature.media.core.SubtitleRef
import mihon.feature.media.core.TorrentMagnet
import mihon.feature.media.core.TorrentRef
import mihon.feature.media.core.VideoFileHints
import mihon.feature.media.runtime.MediaSettingDef
import mihon.feature.media.runtime.mediaJson
import mihon.feature.media.stremio.StremioStreams

/** What a Hayase extension does (`__hayaseShim.parseManifest`): [TORRENT], [SUBTITLE], [WEBSEED]; NZB and the rest are refused. */
enum class HayaseKind(val raw: String) {
    TORRENT("torrent"),
    SUBTITLE("subtitle"),
    WEBSEED("webseed"),
    NZB("nzb"),
    UNKNOWN("unknown"),
    ;

    companion object {
        fun from(raw: String?) = entries.firstOrNull { it.raw == raw } ?: UNKNOWN
    }
}

/** One extension a Hayase manifest lists, as the shim read it: [raw] is the shim's JSON, which `load` takes back. */
class HayaseExtension(val raw: JsonObject) {
    val id: String get() = string("id").orEmpty()
    val name: String get() = string("name") ?: id
    val version: String get() = string("version") ?: "0"
    val kind: HayaseKind get() = HayaseKind.from(string("kind"))
    val supported: Boolean get() = (raw["supported"] as? JsonPrimitive)?.booleanOrNull == true

    /** In words, when [supported] is false (an NZB source: "Usenet is not supported"). */
    val reason: String? get() = string("reason")
    val code: String? get() = string("code")
    val icon: String? get() = string("icon")
    val settings: List<MediaSettingDef> get() = MediaSettingDef.list(raw["settings"])

    private fun string(key: String) = (raw[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
}

/** A manifest read by the shim. */
class HayaseManifest(val version: Int, val name: String?, val extensions: List<HayaseExtension>) {
    companion object {
        fun from(json: String): HayaseManifest {
            val root = mediaJson.parseToJsonElement(json) as? JsonObject
                ?: throw IllegalArgumentException("The Hayase manifest has no object")
            return HayaseManifest(
                version = (root["manifestVersion"] as? JsonPrimitive)?.contentOrNull?.toIntOrNull() ?: 1,
                name = (root["name"] as? JsonPrimitive)?.contentOrNull,
                extensions = (root["extensions"] as? JsonArray).orEmpty().mapNotNull {
                    (it as? JsonObject)?.let(::HayaseExtension)
                },
            )
        }
    }
}

/** What the app asks a torrent or subtitle source (`contracts/source-shims/README.md`, Hayase). */
data class HayaseQuery(
    val anilistId: Long,
    val titles: List<String>,
    val episode: Int? = null,
    val episodeCount: Int? = null,
    val anidbAid: Long? = null,
    val anidbEid: Long? = null,
    /** "1080" or "1080p". */
    val resolution: String = "1080",
    val exclusions: List<String> = emptyList(),
    val type: String? = null,
) {
    fun toJson(): JsonObject = JsonObject(
        buildMap {
            put("anilistId", JsonPrimitive(anilistId))
            anidbAid?.let { put("anidbAid", JsonPrimitive(it)) }
            anidbEid?.let { put("anidbEid", JsonPrimitive(it)) }
            put("titles", JsonArray(titles.map(::JsonPrimitive)))
            episode?.let { put("episode", JsonPrimitive(it)) }
            episodeCount?.let { put("episodeCount", JsonPrimitive(it)) }
            put("resolution", JsonPrimitive(resolution))
            put("exclusions", JsonArray(exclusions.map(::JsonPrimitive)))
            type?.let { put("type", JsonPrimitive(it)) }
        },
    )
}

/** The shim's offers and tracks as the app's streams and subtitles. */
object HayaseResults {

    /**
     * A source's `{offers, skipped}` as streams: an offer with an info hash is a torrent stream (the picker lists it
     * and the torrent engine starts it, like a Stremio `infoHash` stream); a web-seed result without one
     * (`direct: true`) is an ordinary web stream. Best and most-seeded first.
     */
    fun streams(sourceName: String, result: JsonElement?): List<MediaStream> {
        val offers = ((result as? JsonObject)?.get("offers") as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
        return offers.mapNotNull { stream(sourceName, it) }
            .sortedWith(
                compareBy<MediaStream> { it.origin != "best" }
                    .thenBy { -(it.torrent?.seeders ?: -1) },
            )
            .map { it.copy(origin = null) }
            .distinctBy { it.url }
    }

    private fun stream(sourceName: String, offer: JsonObject): MediaStream? {
        val title = offer.text("title").orEmpty()
        val size = (offer["size"] as? JsonPrimitive)?.doubleOrNull?.toLong()?.takeIf { it > 0 }
        val hash = offer.text("infoHash")?.let(TorrentMagnet::infoHash)
        val best = (offer["best"] as? JsonPrimitive)?.booleanOrNull == true
        val marker = if (best) "best" else null
        if (hash == null) {
            val url = offer.text("url")?.takeIf { it.startsWith("http", ignoreCase = true) } ?: return null
            return MediaStream(
                url = url,
                quality = StremioStreams.quality(title),
                label = sourceName,
                container = StreamContainer.sniff(url),
                detail = title.ifBlank { null },
                sizeBytes = size,
                origin = marker,
            )
        }
        val fileIdx = (offer["fileIdx"] as? JsonPrimitive)?.contentOrNull?.toIntOrNull()?.takeIf { it >= 0 }
        val sources = (offer["sources"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
        val seeders = (offer["seeders"] as? JsonPrimitive)?.doubleOrNull?.toInt()
        return MediaStream(
            url = TorrentMagnet.identity(hash, fileIdx),
            quality = StremioStreams.quality(title),
            label = sourceName,
            container = StreamContainer.sniff("https://file/$title"),
            kind = StreamKind.UNKNOWN,
            file = VideoFileHints(videoSize = size).takeIf { size != null },
            detail = title.ifBlank { null },
            torrent = TorrentRef(hash, fileIdx, sources, seeders),
            sizeBytes = size,
            origin = marker,
        )
    }

    /** `[{url, lang, label, format, default}]` as subtitle refs, repeated addresses dropped. */
    fun subtitles(result: JsonElement?): List<SubtitleRef> =
        (result as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }.mapNotNull { track ->
            val url = track.text("url") ?: return@mapNotNull null
            val lang = track.text("lang")?.takeIf { it != "und" }
            SubtitleRef(url, track.text("label") ?: lang ?: "Subtitles", lang)
        }.distinctBy { it.url }

    private fun JsonObject.text(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
}

/** Which of a Hayase extension's option rows the settings screen can show. */
object HayaseSettings {
    private val supported = setOf("text", "bool", "enum", "secret", "number")

    fun isSupported(definition: MediaSettingDef): Boolean = definition.type in supported
}
