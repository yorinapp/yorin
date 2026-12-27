package mihon.feature.media.discover.seeall

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.media.stremio.StremioCatalog
import mihon.feature.media.stremio.StremioRoutes
import org.junit.jupiter.api.Test
import java.io.File
import java.time.LocalDate

/** `contracts/fixtures/discover/see-all-cases.json`, as every app runs it. */
class SeeAllFixturesTest {

    private val cases: JsonObject = generateSequence(File(System.getProperty("user.dir")).absoluteFile) {
        it.parentFile
    }
        .map { File(it, "contracts/fixtures/discover/see-all-cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    private fun section(name: String) = cases.getValue(name).jsonArray.map { it.jsonObject }

    private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull

    private fun JsonElement?.int(): Int? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.intOrNull

    private fun JsonElement?.obj() = this!!.jsonObject

    private fun JsonElement?.texts() = (this as JsonArray).map { it.jsonPrimitive.content }

    @Test
    fun genres() {
        SeeAll.GENRES shouldBe section("genres").map {
            SeeAll.Genre(
                id = it["id"].text()!!,
                label = it["label"].text()!!,
                trakt = it["trakt"].text(),
                tmdbMovie = it["tmdbMovie"].int(),
                tmdbTv = it["tmdbTv"].int(),
                cinemeta = it["cinemeta"].text(),
            )
        }
    }

    @Test
    fun yearMenu() = section("yearMenu").forEach { case ->
        val out = case["out"].obj()
        val menu = SeeAll.yearMenu(case["currentYear"].int()!!)
        menu shouldBe SeeAll.YearMenu(
            decades = out.getValue("decades").jsonArray.map { it.jsonPrimitive.int },
            firstYear = out["firstYear"].int()!!,
            lastYear = out["lastYear"].int()!!,
        )
    }

    @Test
    fun capabilities() = section("capabilities").forEach { case ->
        val row = case["row"].obj()
        val out = case["out"].obj()
        withClue(case["name"].text()!!) {
            SeeAll.capabilities(row["source"].text()!!, row["list"].text()) shouldBe SeeAll.Capabilities(
                sorts = out["sorts"].texts(),
                kinds = out["kinds"].texts(),
                year = out.getValue("year").jsonPrimitive.boolean,
                decade = out.getValue("decade").jsonPrimitive.boolean,
                genre = out["genre"].text(),
                exclusive = out.getValue("exclusive").jsonPrimitive.boolean,
                pageSize = out["pageSize"].int()!!,
            )
        }
    }

    @Test
    fun requests() = section("requests").forEach { case ->
        val input = case["in"].obj()
        val genre = input["genre"].text()
        val url = when (input["source"].text()) {
            "trakt" -> SeeAll.traktUrl(
                sort = input["sort"].text()!!,
                kind = input["kind"].text()!!,
                page = input["page"].int()!!,
                year = input["year"].int(),
                decade = input["decade"].int(),
                genre = genre,
            )
            "tmdb" -> SeeAll.tmdbUpcomingUrl(LocalDate.parse(input["today"].text()!!), input["page"].int()!!, genre)
            else -> {
                val year = input["year"].int()
                val type = input["kind"].text()!!
                val id = SeeAll.cinemetaCatalogId(input["sort"].text()!!, year)
                val name = SeeAll.GENRES.firstOrNull { it.id == genre }?.cinemeta
                StremioRoutes.catalog(
                    "https://v3-cinemeta.strem.io/manifest.json",
                    StremioCatalog(type, id, id),
                    SeeAll.cinemetaExtra(year, name, input["loaded"].int()!!),
                )
            }
        }
        withClue(case["name"].text()!!) { url shouldBe case["out"].text() }
    }

    @Test
    fun anilistDecade() = section("anilistDecade").forEach { case ->
        val out = case["out"].obj()
        SeeAll.anilistDecade(case["in"].obj()["decade"].int()!!) shouldBe
            (out["startDate_greater"].int()!! to out["startDate_lesser"].int()!!)
    }

    @Test
    fun paging() = section("paging").forEach { case ->
        val input = case["in"].obj()
        withClue(case["name"].text()!!) {
            SeeAll.hasMore(
                input["pageSize"].int()!!,
                input["got"].int()!!,
                input["page"].int()!!,
                input["totalPages"].int(),
            ) shouldBe case["out"].obj().getValue("more").jsonPrimitive.boolean
        }
    }

    @Test
    fun `titles that come back twice are dropped`() {
        SeeAll.append(listOf(1, 2), listOf(2, 3, 3)) { it } shouldBe listOf(1, 2, 3)
    }
}
