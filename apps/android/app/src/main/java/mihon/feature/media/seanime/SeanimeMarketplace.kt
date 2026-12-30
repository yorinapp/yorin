package mihon.feature.media.seanime

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import mihon.feature.jssources.ShimRepoReader
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** One extension a marketplace lists: [json] is its row, [manifestUrl] where its manifest lives. */
data class SeanimeListing(
    val marketplace: String,
    val id: String,
    val name: String,
    val type: String,
    val version: String,
    /** The content language; the row's `language` is the code's. */
    val lang: String,
    val language: String,
    val icon: String?,
    val nsfw: Boolean,
    val manifestUrl: String,
    val json: String,
) {
    /** Null for what never runs here (plugins, custom sources). */
    val kind: SeanimeKind?
        get() = when (type) {
            "manga-provider" -> SeanimeKind.MANGA
            "onlinestream-provider" -> SeanimeKind.STREAM
            "anime-torrent-provider" -> SeanimeKind.TORRENT
            else -> null
        }

    /** One id may name a manga and an anime provider. */
    val key: String get() = "$type:$id"

    /** Why it can't be installed, in the words of the shim (`contracts/source-shims/seanime`). */
    val unsupported: String?
        get() = when {
            type == "plugin" -> "Seanime plugins are not supported in Yorin"
            kind == null -> "This kind of Seanime extension ($type) is not supported in Yorin yet"
            language == "go" -> "Seanime extensions written in Go are not supported in Yorin"
            language == "typescript" ->
                "TypeScript extensions need converting to JavaScript, which Yorin can't do yet"
            language != "javascript" -> "Seanime extensions in $language are not supported in Yorin"
            else -> null
        }
}

/** A Seanime marketplace: a JSON array of extension manifests (or summaries of them). */
object SeanimeMarketplace {

    /** The rows of [text] read from [url]; null when it is not a list, such as a single manifest. */
    fun read(url: String, text: String): List<SeanimeListing>? {
        val rows = runCatching { Json.parseToJsonElement(text) }.getOrNull() as? JsonArray ?: return null
        return rows.mapNotNull { element ->
            val row = element as? JsonObject ?: return@mapNotNull null
            if (!SeanimeRows.hasAddress(row)) return@mapNotNull null
            fun string(key: String) = (row[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
            val id = string("id") ?: return@mapNotNull null
            SeanimeListing(
                marketplace = url,
                id = id,
                name = string("name") ?: id,
                type = string("type").orEmpty(),
                version = string("version") ?: "0",
                lang = ShimRepoReader.lang(string("lang") ?: "en"),
                language = string("language")?.lowercase()?.ifEmpty { null } ?: "javascript",
                icon = string("icon"),
                nsfw = (row["nsfw"] as? JsonPrimitive)?.booleanOrNull == true,
                manifestUrl = string("manifestURI")?.let { url.toHttpUrlOrNull()?.resolve(it)?.toString() } ?: url,
                json = row.toString(),
            )
        }.distinctBy { it.key }
    }
}
