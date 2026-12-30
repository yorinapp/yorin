package mihon.feature.suggestions

import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.POST
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody

/**
 * The title a recommendation shows (`userPreferred`, else romaji, else English) and the English title to show under
 * it when English titles are on: null when AniList has none or it matches the main title apart from case. Null when
 * untitled.
 */
fun recommendationTitles(userPreferred: String?, romaji: String?, english: String?): Pair<String, String?>? {
    val title = listOf(userPreferred, romaji, english).firstNotNullOfOrNull { it?.trim()?.takeIf(String::isNotEmpty) }
        ?: return null
    val subtitle = english?.trim()?.takeIf { it.isNotEmpty() && !it.equals(title, ignoreCase = true) }
    return title to subtitle
}

/** AniList's recommendations and the English title of those that have a different one, by AniList id. */
data class ProviderRecommendations(
    val items: List<Suggestions.Recommendation>,
    val english: Map<Int, String> = emptyMap(),
)

/** A MangaUpdates search hit: its series id and title. */
data class MangaUpdatesCandidate(val id: Int, val title: String)

/** The three public APIs, without a login. Throws when one can't be reached or answers an error. */
interface SuggestionsRemote {
    suspend fun aniListSearch(title: String, kind: SuggestionKind): List<Suggestions.AniListCandidate>
    suspend fun aniListRecommendations(id: Int, kind: SuggestionKind): ProviderRecommendations
    suspend fun mangaUpdatesSearch(title: String): List<MangaUpdatesCandidate>
    suspend fun mangaUpdatesRecommendations(id: Int): List<Suggestions.Recommendation>
    suspend fun jikanRecommendations(malId: Int, kind: SuggestionKind): List<Suggestions.Recommendation>
}

/** Reading the three APIs' JSON; pure, so it is tested with recorded answers. */
object SuggestionsParsing {
    private val json = Json { ignoreUnknownKeys = true }

    private fun JsonElement?.obj(): JsonObject? = this as? JsonObject
    private fun JsonElement?.arr(): JsonArray? = this as? JsonArray
    private fun JsonElement?.text(): String? =
        (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull?.takeIf { it.isNotBlank() }
    private fun JsonElement?.int(): Int? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.intOrNull

    fun parse(body: String): JsonObject = json.parseToJsonElement(body).jsonObject

    /** `Page.media` of the AniList search query. */
    fun aniListCandidates(body: String): List<Suggestions.AniListCandidate> =
        parse(body)["data"].obj()?.get("Page").obj()?.get("media").arr().orEmpty().mapNotNull { node ->
            val media = node.obj() ?: return@mapNotNull null
            val id = media["id"].int() ?: return@mapNotNull null
            val title = media["title"].obj()
            Suggestions.AniListCandidate(
                id = id,
                idMal = media["idMal"].int(),
                romaji = title?.get("romaji").text(),
                english = title?.get("english").text(),
                native = title?.get("native").text(),
                synonyms = media["synonyms"].arr().orEmpty().mapNotNull { it.text() },
            )
        }

    /** `Media.recommendations.nodes` of the AniList recommendations query, in rating order. */
    fun aniListRecommendations(body: String): ProviderRecommendations {
        val english = mutableMapOf<Int, String>()
        val items = parse(body)["data"].obj()?.get("Media").obj()?.get("recommendations").obj()?.get("nodes").arr()
            .orEmpty()
            .mapNotNull { node ->
                val item = node.obj() ?: return@mapNotNull null
                val media = item["mediaRecommendation"].obj() ?: return@mapNotNull null
                val id = media["id"].int() ?: return@mapNotNull null
                val title = media["title"].obj()
                val (name, englishTitle) = recommendationTitles(
                    title?.get("userPreferred").text(),
                    title?.get("romaji").text(),
                    title?.get("english").text(),
                ) ?: return@mapNotNull null
                if (englishTitle != null) english[id] = englishTitle
                Suggestions.Recommendation(
                    id = id,
                    malId = media["idMal"].int(),
                    title = name,
                    altTitles = listOfNotNull(title?.get("english").text(), title?.get("native").text()) +
                        media["synonyms"].arr().orEmpty().mapNotNull { it.text() },
                    cover = media["coverImage"].obj()?.get("large").text(),
                    rating = item["rating"].int(),
                )
            }
        return ProviderRecommendations(items, english)
    }

    /** `results[].record` of the MangaUpdates `series/search` answer. */
    fun mangaUpdatesCandidates(body: String): List<MangaUpdatesCandidate> =
        parse(body)["results"].arr().orEmpty().mapNotNull { node ->
            val record = node.obj()?.get("record").obj() ?: return@mapNotNull null
            MangaUpdatesCandidate(
                id = record["series_id"].int() ?: return@mapNotNull null,
                title = record["title"].text() ?: return@mapNotNull null,
            )
        }

    /**
     * `recommendations` then `category_recommendations` of a MangaUpdates series, each by weight. The answer has no
     * covers, so a title merged with an AniList or MyAnimeList one takes theirs.
     */
    fun mangaUpdatesRecommendations(body: String): List<Suggestions.Recommendation> {
        val series = parse(body)
        return listOf("recommendations", "category_recommendations").flatMap { key ->
            series[key].arr().orEmpty().mapNotNull { node ->
                val item = node.obj() ?: return@mapNotNull null
                Suggestions.Recommendation(
                    id = item["series_id"].int() ?: return@mapNotNull null,
                    title = item["series_name"].text() ?: return@mapNotNull null,
                    rating = null,
                ) to (item["weight"].int() ?: 0)
            }.sortedByDescending { it.second }.map { it.first }
        }.distinctBy { it.id }
    }

    /** `data[].entry` of the Jikan recommendations answer, most votes first as sent. */
    fun jikanRecommendations(body: String): List<Suggestions.Recommendation> =
        parse(body)["data"].arr().orEmpty().mapNotNull { node ->
            val entry = node.obj()?.get("entry").obj() ?: return@mapNotNull null
            Suggestions.Recommendation(
                id = entry["mal_id"].int() ?: return@mapNotNull null,
                title = entry["title"].text() ?: return@mapNotNull null,
                cover = entry["images"].obj()?.get("jpg").obj()?.get("image_url").text(),
            )
        }
}

/** [SuggestionsRemote] over the app's HTTP client. */
class NetworkSuggestionsRemote(private val networkHelper: NetworkHelper) : SuggestionsRemote {

    private suspend fun get(url: String): String = withContext(Dispatchers.IO) {
        networkHelper.client.newCall(GET(url)).awaitSuccess().body.use { it.string() }
    }

    private suspend fun post(url: String, body: JsonObject): String = withContext(Dispatchers.IO) {
        networkHelper.client.newCall(POST(url, body = body.toString().toRequestBody(JSON)))
            .awaitSuccess().body.use { it.string() }
    }

    private suspend fun aniList(query: String, variables: JsonObject): String =
        post(
            ANILIST,
            buildJsonObject {
                put("query", query)
                put("variables", variables)
            },
        )

    override suspend fun aniListSearch(title: String, kind: SuggestionKind) = SuggestionsParsing.aniListCandidates(
        aniList(
            SEARCH_QUERY,
            buildJsonObject {
                put("search", title)
                put("type", kind.anilistType)
            },
        ),
    )

    override suspend fun aniListRecommendations(id: Int, kind: SuggestionKind) =
        SuggestionsParsing.aniListRecommendations(
            aniList(RECOMMENDATIONS_QUERY, buildJsonObject { put("id", id) }),
        )

    override suspend fun mangaUpdatesSearch(title: String) = SuggestionsParsing.mangaUpdatesCandidates(
        post(
            "$MANGAUPDATES/series/search",
            buildJsonObject {
                put("search", title)
                put("perpage", 5)
            },
        ),
    )

    override suspend fun mangaUpdatesRecommendations(id: Int) =
        SuggestionsParsing.mangaUpdatesRecommendations(get("$MANGAUPDATES/series/$id"))

    override suspend fun jikanRecommendations(malId: Int, kind: SuggestionKind) =
        SuggestionsParsing.jikanRecommendations(get("$JIKAN/${kind.jikanPath}/$malId/recommendations"))

    private companion object {
        const val ANILIST = "https://graphql.anilist.co/"
        const val MANGAUPDATES = "https://api.mangaupdates.com/v1"
        const val JIKAN = "https://api.jikan.moe/v4"
        val JSON = "application/json".toMediaType()

        const val SEARCH_QUERY = "query(\$search: String, \$type: MediaType) { Page(perPage: 6) { " +
            "media(search: \$search, type: \$type) { id idMal title { romaji english native } synonyms } } }"
        const val RECOMMENDATIONS_QUERY = "query(\$id: Int) { Media(id: \$id) { recommendations(sort: RATING_DESC, " +
            "perPage: 25) { nodes { rating mediaRecommendation { id idMal title { userPreferred romaji english " +
            "native } synonyms coverImage { large } } } } } }"
    }
}
