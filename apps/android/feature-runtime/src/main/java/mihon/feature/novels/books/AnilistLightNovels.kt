package mihon.feature.novels.books

import eu.kanade.tachiyomi.data.track.anilist.AnilistAnimeRequests
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.Request

/** AniList's light novels (the MANGA type, format NOVEL) as book metadata: search and Discover's trending row. */
object AnilistLightNovels {
    private const val FIELDS =
        "id title { userPreferred romaji english } coverImage { large } description(asHtml: false) " +
            "startDate { year } format"

    const val SEARCH = "query (\$search: String, \$perPage: Int) { Page(perPage: \$perPage) " +
        "{ media(search: \$search, type: MANGA, format: NOVEL, isAdult: false) { $FIELDS } } }"

    const val TRENDING = "query (\$sort: [MediaSort], \$perPage: Int) { Page(page: 1, perPage: \$perPage) " +
        "{ media(type: MANGA, sort: \$sort, isAdult: false, format: NOVEL) { $FIELDS } } }"

    fun search(query: String, perPage: Int): Request = AnilistAnimeRequests.request(
        SEARCH,
        buildJsonObject {
            put("search", query)
            put("perPage", perPage)
        },
    )

    fun trending(perPage: Int): Request = AnilistAnimeRequests.request(
        TRENDING,
        buildJsonObject {
            put("sort", buildJsonArray { add(JsonPrimitive("TRENDING_DESC")) })
            put("perPage", perPage.coerceIn(1, 50))
        },
    )

    private fun JsonElement?.text() = (this as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    /** The books in the `data` of an answer; AniList gives no authors. */
    fun parse(data: JsonObject): List<CatalogBook> =
        (((data["Page"] as? JsonObject)?.get("media")) as? JsonArray).orEmpty().mapNotNull { element ->
            val media = element as? JsonObject ?: return@mapNotNull null
            val id = (media["id"] as? JsonPrimitive)?.longOrNull?.takeIf { it > 0 } ?: return@mapNotNull null
            val titles = media["title"] as? JsonObject
            val title = listOf("userPreferred", "english", "romaji").firstNotNullOfOrNull { titles?.get(it).text() }
                ?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            CatalogBook(
                title = title,
                year = ((media["startDate"] as? JsonObject)?.get("year") as? JsonPrimitive)?.intOrNull,
                coverUrl = (media["coverImage"] as? JsonObject)?.get("large").text(),
                description = media["description"].text()?.replace(Regex("<[^>]*>"), "")?.trim()
                    ?.takeIf { it.isNotEmpty() },
                anilist = id.toString(),
                lightNovel = true,
            )
        }
}
