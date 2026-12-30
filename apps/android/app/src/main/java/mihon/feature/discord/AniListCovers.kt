package mihon.feature.discord

import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import mihon.feature.titles.TitleAliasRules
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** A title's AniList cover and whether AniList marks it 18+. */
data class ResolvedCover(val url: String, val adult: Boolean)

/** Where presence gets a cover for a title whose own is not public. Both throw on a network error. */
interface CoverLookup {
    /** The cover of a title already linked to AniList. */
    suspend fun byId(id: Long, manga: Boolean): ResolvedCover?

    /** The cover of the first AniList entry whose name equals [title] after normalising (a strong match only). */
    suspend fun search(kind: PresenceEvent.Kind, title: String): ResolvedCover?
}

object NoCoverLookup : CoverLookup {
    override suspend fun byId(id: Long, manga: Boolean): ResolvedCover? = null
    override suspend fun search(kind: PresenceEvent.Kind, title: String): ResolvedCover? = null
}

class AniListCovers(private val client: OkHttpClient, private val json: Json) : CoverLookup {

    override suspend fun byId(id: Long, manga: Boolean): ResolvedCover? {
        val data = run(
            "query (\$id: Int) { Media(id: \$id) { id isAdult coverImage { large extraLarge } } }",
            buildJsonObject { put("id", id) },
        )
        return cover(data["Media"] as? JsonObject)
    }

    override suspend fun search(kind: PresenceEvent.Kind, title: String): ResolvedCover? {
        val key = TitleAliasRules.normalise(title)
        if (key.isEmpty()) return null
        val (type, format) = when (kind) {
            PresenceEvent.Kind.NOVEL -> "MANGA" to "format: NOVEL"
            PresenceEvent.Kind.MANGA -> "MANGA" to "format_not_in: [NOVEL]"
            else -> "ANIME" to ""
        }
        val data = run(
            "query (\$query: String, \$type: MediaType) { Page (perPage: 10) { media(search: \$query, type: \$type, " +
                "$format) { id isAdult title { romaji english native } synonyms coverImage { large extraLarge } } } }",
            buildJsonObject {
                put("query", title)
                put("type", type)
            },
        )
        val list = (data["Page"] as? JsonObject)?.get("media") as? JsonArray ?: return null
        for (item in list) {
            val media = item as? JsonObject ?: continue
            val titles = (media["title"] as? JsonObject)?.values.orEmpty()
            val names = (titles + (media["synonyms"] as? JsonArray).orEmpty())
                .mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
            if (names.any { TitleAliasRules.normalise(it) == key }) return cover(media)
        }
        return null
    }

    private fun cover(media: JsonObject?): ResolvedCover? {
        media ?: return null
        val image = media["coverImage"] as? JsonObject
        val url = image?.get("extraLarge")?.jsonPrimitive?.contentOrNull
            ?: image?.get("large")?.jsonPrimitive?.contentOrNull
            ?: return null
        media["id"]?.jsonPrimitive?.longOrNull ?: return null
        return ResolvedCover(url, media["isAdult"]?.jsonPrimitive?.booleanOrNull ?: false)
    }

    private suspend fun run(query: String, variables: JsonObject): JsonObject = withContext(Dispatchers.IO) {
        val body = buildJsonObject {
            put("query", query)
            put("variables", variables)
        }.toString().toRequestBody("application/json".toMediaType())
        val request = Request.Builder().url(API_URL).post(body).header("Accept", "application/json").build()
        val text = client.newCall(request).awaitSuccess().use { it.body.string() }
        json.parseToJsonElement(text).jsonObject["data"] as? JsonObject ?: JsonObject(emptyMap())
    }

    private companion object {
        const val API_URL = "https://graphql.anilist.co"
    }
}
