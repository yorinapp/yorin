package mihon.feature.suggestions

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import org.junit.jupiter.api.Test
import java.io.File
import kotlin.math.abs

/** `contracts/fixtures/suggestions/cases.json`, as iOS, desktop and Flutter check it. */
class SuggestionsTest {

    private val fixture: JsonObject = generateSequence(File(System.getProperty("user.dir")).absoluteFile) {
        it.parentFile
    }
        .map { File(it, "contracts/fixtures/suggestions/cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull

    private fun JsonElement?.int(): Int? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.intOrNull

    private fun JsonElement?.long(): Long? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.longOrNull

    private fun JsonElement?.bool(): Boolean = (this as? JsonPrimitive)?.booleanOrNull ?: false

    private fun JsonElement?.strings(): List<String> = (this as? JsonArray).orEmpty().mapNotNull { it.text() }

    private fun cases(section: String): List<JsonObject> =
        fixture[section]!!.jsonArray.map { it.jsonObject }.also { (it.isNotEmpty()) shouldBe true }

    @Test
    fun `constants match the fixture`() {
        val limits = fixture["limits"]!!.jsonObject
        limits["maxSearches"].int() shouldBe Suggestions.MAX_SEARCHES
        limits["maxConcurrent"].int() shouldBe Suggestions.MAX_CONCURRENT
        limits["rowCap"].int() shouldBe Suggestions.ROW_CAP
        limits["fullCap"].int() shouldBe Suggestions.FULL_CAP
        limits["fullPages"].int() shouldBe Suggestions.FULL_PAGES
        (limits["anilistThreshold"] as JsonPrimitive).doubleOrNull shouldBe Suggestions.ANILIST_THRESHOLD
        limits["agreeBonus"].int() shouldBe Suggestions.AGREE_BONUS
        limits["rankWeightTop"].int() shouldBe Suggestions.RANK_WEIGHT_TOP
        fixture["stopwords"].strings() shouldBe Suggestions.stopwords
    }

    @Test
    fun keywords() {
        for (case in cases("keywords")) {
            val got = Suggestions.keywords(case["title"].text().orEmpty(), case["altTitles"].strings())
            (case["name"].text() to got) shouldBe (case["name"].text() to case["expect"].strings())
        }
    }

    private fun entry(v: JsonElement) = v.jsonObject.let {
        Suggestions.SourceEntry(it["url"].text().orEmpty(), it["title"].text().orEmpty())
    }

    @Test
    fun `merge source results`() {
        for (case in cases("sourceMerge")) {
            val got = Suggestions.mergeSourceResults(
                series = entry(case["self"]!!),
                searches = case["searches"]!!.jsonArray.map { s -> s.jsonArray.map(::entry) },
                library = case["library"].strings().toSet(),
                cap = if (case["cap"].text() == "full") Suggestions.FULL_CAP else Suggestions.ROW_CAP,
            )
            val want = case["expect"]!!.jsonArray.map { it.jsonObject }.map {
                Suggestions.SourceSuggestion(
                    it["url"].text().orEmpty(),
                    it["title"].text().orEmpty(),
                    it["hits"].int() ?: 0,
                    it["inLibrary"].bool(),
                )
            }
            (case["name"].text() to got) shouldBe (case["name"].text() to want)
        }
    }

    @Test
    fun `match AniList`() {
        for (case in cases("anilistMatch")) {
            val name = case["name"].text()
            val candidates = case["candidates"]!!.jsonArray.map { it.jsonObject }.map {
                Suggestions.AniListCandidate(
                    id = it["id"].int() ?: 0,
                    idMal = it["idMal"].int(),
                    romaji = it["romaji"].text(),
                    english = it["english"].text(),
                    native = it["native"].text(),
                    synonyms = it["synonyms"].strings(),
                )
            }
            val got = Suggestions.matchAniList(candidates, case["title"].text().orEmpty(), case["synonyms"].strings())
            val want = case["expect"] as? JsonObject
            if (want == null) {
                (name to got) shouldBe (name to null)
            } else {
                (name to got?.id) shouldBe (name to want["id"].int())
                (name to got?.idMal) shouldBe (name to want["idMal"].int())
                val score = (want["score"] as JsonPrimitive).doubleOrNull!!
                (name to (abs(got!!.score - score) < 0.001)) shouldBe (name to true)
            }
        }
    }

    @Test
    fun `merge recommendations`() {
        for (case in cases("recommendations")) {
            val lists = case["providers"]!!.jsonObject
            val providers = Suggestions.Provider.entries.mapNotNull { p ->
                val list = lists[p.key] as? JsonArray ?: return@mapNotNull null
                p to list.map { it.jsonObject }.map {
                    Suggestions.Recommendation(
                        id = it["id"].int() ?: 0,
                        malId = it["malId"].int(),
                        title = it["title"].text().orEmpty(),
                        altTitles = it["altTitles"].strings(),
                        cover = it["cover"].text(),
                        rating = it["rating"].int(),
                    )
                }
            }.toMap()
            val got = Suggestions.mergeRecommendations(providers).map {
                listOf(
                    it.title,
                    it.cover,
                    it.ids[Suggestions.Provider.ANILIST],
                    it.ids[Suggestions.Provider.MANGAUPDATES],
                    it.malId,
                    it.providers.map { p -> p.key },
                    it.score,
                )
            }
            val want = case["expect"]!!.jsonArray.map { it.jsonObject }.map {
                listOf(
                    it["title"].text(),
                    it["cover"].text(),
                    it["anilistId"].int(),
                    it["mangaupdatesId"].int(),
                    it["malId"].int(),
                    it["providers"].strings(),
                    it["score"].int(),
                )
            }
            (case["name"].text() to got) shouldBe (case["name"].text() to want)
        }
    }

    @Test
    fun `cache keys and freshness`() {
        for (case in cases("cacheKeys")) {
            val got = if (case["row"].text() == "recommended") {
                Suggestions.recommendedCacheKey(
                    case["kind"].text().orEmpty(),
                    case["anilistId"].int(),
                    case["malId"].int(),
                    case["mangaupdatesId"].int(),
                )
            } else {
                Suggestions.sourceCacheKey(case["sourceId"].text().orEmpty(), case["url"].text().orEmpty())
            }
            (case["name"].text() to got) shouldBe (case["name"].text() to case["expect"].text())
        }
        for (case in cases("cacheFreshness")) {
            val row = Suggestions.Row.valueOf(case["row"].text()!!.uppercase())
            val ttl = Suggestions.ttl(row, case["empty"].bool())
            val want = case["expect"]!!.jsonObject
            (case["name"].text() to ttl) shouldBe (case["name"].text() to want["ttlSeconds"].long())
            val fresh = Suggestions.isFresh(case["storedAt"].long()!!, case["now"].long()!!, ttl)
            (case["name"].text() to fresh) shouldBe (case["name"].text() to want["fresh"].bool())
        }
    }
}
