package mihon.feature.media.stremio.importer

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.put
import mihon.feature.media.stremio.importer.StremioImportRules.Item
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/stremio-import`: the Stremio import's rules, Android being the first to pass them. */
class StremioImportFixturesTest {

    private fun fixture(name: String): JsonObject =
        Json.parseToJsonElement(File(System.getProperty("yorin.stremioImport.fixtures"), name).readText()).jsonObject

    private fun JsonObject.cases(key: String = "cases") = getValue(key).jsonArray.map { it.jsonObject }
    private val JsonElement.str get() = jsonPrimitive.content
    private val JsonElement?.strOrNull get() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content
    private val JsonElement?.longOrNull get() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.long
    private val JsonElement?.intOrNull get() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.int
    private val JsonElement?.boolOrNull get() = (this as? JsonPrimitive)?.takeUnless { it is JsonNull }?.boolean
    private val JsonElement?.obj get() = this as? JsonObject

    @Test
    fun `library items`() {
        val fixture = fixture("library-items.json")
        val cases = fixture.cases()
        cases.size shouldBe 30
        val classified = cases.map { case ->
            val got = StremioImportRules.classify(case.getValue("item"))
            val expect = case.getValue("expect").jsonObject
            withClue(case.getValue("name").str) {
                when (expect.getValue("class").str) {
                    "skip" -> (got as Item.Skipped).reason.code shouldBe expect.getValue("reason").str
                    "library" -> entryJson((got as Item.Library).entry) shouldBe expect.getValue("entry")
                    "history" -> entryJson((got as Item.History).entry) shouldBe expect.getValue("entry")
                    else -> error("unknown class")
                }
            }
            got
        }
        val entries = classified.mapNotNull { (it as? Item.Library)?.entry ?: (it as? Item.History)?.entry }
        val summary = fixture.getValue("summary").jsonObject
        classified.count { it is Item.Library } shouldBe summary.getValue("library").jsonPrimitive.int
        classified.count { it is Item.History } shouldBe summary.getValue("history").jsonPrimitive.int
        classified.filterIsInstance<Item.Skipped>().groupingBy { it.reason.code }.eachCount() shouldBe
            summary.getValue("skip").jsonObject.mapValues { it.value.jsonPrimitive.int }
        StremioImportRules.Kind.entries.forEach { kind ->
            entries.count { it.kind == kind } shouldBe summary.getValue(kind.code).jsonPrimitive.int
        }
        entries.count { it.resume != null } shouldBe summary.getValue("inProgress").jsonPrimitive.int
    }

    private fun entryJson(entry: StremioImportRules.Entry): JsonObject = buildJsonObject {
        put("kind", entry.kind.code)
        put("stremioType", entry.stremioType)
        put("imdbId", entry.imdbId)
        put("kitsuId", entry.kitsuId)
        put("stremioUrl", entry.stremioUrl)
        put("title", entry.title)
        put("year", entry.year)
        put("poster", entry.poster)
        put("addedAt", entry.addedAt)
        put("mtime", entry.mtime)
        put("lastWatched", entry.lastWatched)
        put("watched", entry.watched)
        put("watchedField", entry.watchedField)
        put(
            "resume",
            entry.resume?.let {
                buildJsonObject {
                    put("videoId", it.videoId)
                    put("positionMs", it.positionMs)
                    put("durationMs", it.durationMs)
                }
            } ?: JsonNull,
        )
    }

    @Test
    fun `watched bitfield`() {
        val cases = fixture("watched-bitfield.json").cases()
        cases.size shouldBe 16
        cases.forEach { case ->
            val videos = case.getValue("videos").jsonArray.map {
                val v = it.jsonObject
                StremioImportRules.Video(
                    id = v.getValue("id").str,
                    season = v["season"].intOrNull,
                    episode = v["episode"].intOrNull,
                    released = v["released"].strOrNull,
                )
            }
            withClue(case.getValue("name").str) {
                case["expectSorted"]?.let { sorted ->
                    StremioImportRules.sortVideos(videos).map { it.id } shouldBe sorted.jsonArray.map { it.str }
                }
                val expect = case.getValue("expectWatched").takeUnless { it is JsonNull }?.jsonArray?.map { it.str }
                StremioImportRules.decodeWatched(case.getValue("watched").str, videos) shouldBe expect
            }
        }
    }

    private fun local(element: JsonElement?): StremioImportRules.Local? = element.obj?.let { o ->
        StremioImportRules.Local(
            inLibrary = o.getValue("inLibrary").jsonPrimitive.boolean,
            categories = o.getValue("categories").jsonArray.map { it.str },
            watched = o.getValue("watched").jsonPrimitive.boolean,
            watchedVideoIds = o.getValue("watchedVideoIds").jsonArray.map { it.str }.toSet(),
            resume = o["resume"].obj?.let {
                StremioImportRules.LocalResume(
                    it.getValue("videoId").str,
                    it.getValue("positionMs").jsonPrimitive.long,
                    it["durationMs"].longOrNull,
                    it["lastWatched"].longOrNull,
                )
            },
        )
    }

    @Test
    fun merge() {
        val fixture = fixture("merge.json")
        val cases = fixture.cases()
        cases.size shouldBe 25
        cases.forEach { case ->
            val i = case.getValue("imported").jsonObject
            val imported = StremioImportRules.Imported(
                inLibrary = i.getValue("inLibrary").jsonPrimitive.boolean,
                watched = i["watched"].boolOrNull,
                watchedVideoIds = i.getValue("watchedVideoIds").jsonArray.map { it.str }.toSet(),
                resume = i["resume"].obj?.let {
                    StremioImportRules.Resume(
                        it.getValue("videoId").str,
                        it.getValue("positionMs").jsonPrimitive.long,
                        it["durationMs"].longOrNull,
                    )
                },
                lastWatched = i["lastWatched"].longOrNull,
                mtime = i.getValue("mtime").jsonPrimitive.long,
            )
            val options = case.getValue("options").jsonObject.let {
                StremioImportRules.Options(
                    it.getValue("library").jsonPrimitive.boolean,
                    it.getValue("progress").jsonPrimitive.boolean,
                )
            }
            val expect = case.getValue("expect").jsonObject
            withClue(case.getValue("name").str) {
                val got = StremioImportRules.merge(
                    local(case["local"]),
                    imported,
                    case["lastImportMtime"].longOrNull,
                    options,
                )
                got.action.code shouldBe expect.getValue("action").str
                got.result shouldBe local(expect["result"])
            }
        }
        val watermarks = fixture.cases("watermarks")
        watermarks.size shouldBe 4
        watermarks.forEach { case ->
            withClue(case.getValue("name").str) {
                StremioImportRules.watermark(
                    case["previous"].longOrNull,
                    case.getValue("mtimes").jsonArray.map { it.jsonPrimitive.long },
                ) shouldBe case["expect"].longOrNull
            }
        }
    }

    @Test
    fun addons() {
        val cases = fixture("addons.json").cases()
        cases.size shouldBe 8
        cases.forEach { case ->
            val installed = case.getValue("installed").jsonArray.map {
                val o = it.jsonObject
                StremioImportRules.InstalledAddon(o.getValue("url").str, o.getValue("manifestId").str)
            }
            val expect = case.getValue("expect").jsonObject
            withClue(case.getValue("name").str) {
                val plan = StremioImportRules.addons(case.getValue("collection").jsonObject, installed)
                plan.add shouldBe expect.getValue("add").jsonArray.map {
                    val o = it.jsonObject
                    StremioImportRules.AddonToAdd(
                        o.getValue("url").str,
                        o.getValue("manifestId").str,
                        o.getValue("name").str,
                        o.getValue("secret").jsonPrimitive.boolean,
                    )
                }
                plan.skip.map { Triple(it.url, it.manifestId, it.reason.code) } shouldBe
                    expect.getValue("skip").jsonArray.map {
                        val o = it.jsonObject
                        Triple(o["url"].strOrNull, o["manifestId"].strOrNull, o.getValue("reason").str)
                    }
            }
        }
    }
}
