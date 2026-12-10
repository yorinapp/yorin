package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelBookPlace
import java.io.File

/**
 * `contracts/fixtures/novels/download/replace-cases.json` (iOS and desktop read it too): the rules alone, then every
 * case through the database (library state, categories, the `details` link, moved tracks with their whole row).
 */
class NovelBookPlaceRepositoryTest {

    private val cases: List<JsonObject> = generateSequence(File(System.getProperty("user.dir")).absoluteFile) {
        it.parentFile
    }
        .map { File(it, "contracts/fixtures/novels/download/replace-cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject.getValue("cases").jsonArray.map { c -> c.jsonObject } }

    private fun JsonObject.long(key: String) = getValue(key).jsonPrimitive.long

    private fun JsonObject.entry() = NovelBookPlace.Entry(
        id = long("id"),
        sourceId = get("sourceId")?.jsonPrimitive?.content?.toLong() ?: 0,
        url = get("url")?.jsonPrimitive?.content.orEmpty(),
        downloaded = get("downloaded")?.jsonPrimitive?.boolean ?: false,
        chapterCount = get("chapterCount")?.jsonPrimitive?.long ?: 0,
        favorite = getValue("favorite").jsonPrimitive.boolean,
        dateAdded = long("dateAdded"),
        categories = getValue("categories").jsonArray.map { it.jsonPrimitive.long },
        tracks = getValue("tracks").jsonArray.map {
            NovelBookPlace.Track(it.jsonObject.long("tracker"), it.jsonObject.long("remoteId"))
        },
        details = getValue("details").jsonPrimitive.contentOrNull,
    )

    /** The fields `expected.entries` pins. */
    private fun NovelBookPlace.Entry.outcome() = listOf(id, favorite, dateAdded, categories, tracks, details)

    private fun JsonObject.expected() =
        getValue("expected").jsonObject.getValue("entries").jsonArray.map { it.jsonObject.entry().outcome() }

    private fun JsonObject.navigate() =
        getValue("expected").jsonObject["navigate"]?.jsonPrimitive?.content

    @Test
    fun `cases follow the rules`() {
        (cases.size >= 8) shouldBe true
        cases.forEach { case ->
            val name = case.getValue("name").jsonPrimitive.content
            var entries = case.getValue("entries").jsonArray.map { it.jsonObject.entry() }
            var navigate: String? = null
            if (case.getValue("op").jsonPrimitive.content == "download") {
                val web = entries.first { it.id == case.long("web") }
                val book = entries.first { it.id == case.long("book") }
                val (w, b, n) = NovelBookPlace.afterDownload(web, book, case.long("now"))
                entries = entries.map {
                    if (it.id == w.id) {
                        w
                    } else if (it.id == b.id) {
                        b
                    } else {
                        it
                    }
                }
                navigate = n.name.lowercase()
            } else {
                entries = NovelBookPlace.cleanup(entries)
                Pair(name, NovelBookPlace.cleanup(entries)) shouldBe Pair(name, entries)
            }
            Pair(name, navigate) shouldBe Pair(name, case.navigate())
            Pair(name, entries.sortedBy { it.id }.map { it.outcome() }) shouldBe Pair(name, case.expected())
        }
    }

    @Test
    fun `cases through the database`() = runTest {
        cases.forEach { case ->
            val name = case.getValue("name").jsonPrimitive.content
            val db = inMemoryNovelDatabase()
            val entries = case.getValue("entries").jsonArray.map { it.jsonObject.entry() }
            seed(db, entries)
            val repository = NovelBookPlaceRepositoryImpl(db)
            var navigate: String? = null
            if (case.getValue("op").jsonPrimitive.content == "download") {
                navigate = repository.afterDownload(case.long("web"), case.long("book"), case.long("now"))
                    .name.lowercase()
            } else {
                repository.cleanup()
                Pair(name, repository.cleanup()) shouldBe Pair(name, 0)
            }
            Pair(name, navigate) shouldBe Pair(name, case.navigate())
            val want = case.expected()
            val got = want.map { repository.entry(it[0] as Long)!!.outcome() }
            Pair(name, got) shouldBe Pair(name, want)
            // A moved track keeps its whole row, and the library lists exactly the favourites.
            entries.forEach { e ->
                db.novel_trackQueries.getByNovelId(e.id).awaitAsList().forEach {
                    Pair(name, Triple(it.last_chapter_read, it.status, it.score)) shouldBe
                        Pair(name, Triple(3.0, 1L, 7.0))
                }
            }
            val library = NovelRepositoryImpl(db).getLibrary().map { it.novel.id }.toSet()
            Pair(name, library) shouldBe Pair(name, want.filter { it[1] == true }.map { it[0] as Long }.toSet())
        }
    }

    private suspend fun seed(db: NovelDatabase, entries: List<NovelBookPlace.Entry>) {
        val categories = NovelCategoryRepositoryImpl(db)
        val ids = (1..3).map { categories.create("C$it") }
        ids shouldBe listOf(1L, 2L, 3L)
        entries.forEach { e ->
            db.novelQueries.insert(
                sourceId = e.sourceId,
                url = e.url,
                title = "T",
                author = null,
                artist = null,
                description = null,
                genre = null,
                status = 0,
                coverUrl = null,
                kind = if (e.downloaded) 2L else 0L,
                favorite = e.favorite,
                dateAdded = e.dateAdded,
                lastUpdate = 0,
                initialized = false,
                viewerFlags = 0,
                chapterFlags = 0,
                filePath = if (e.downloaded) "books/${e.id}.epub" else null,
                fileSha256 = if (e.downloaded) e.id.toString().padStart(64, '0') else null,
            ).awaitAsOne() shouldBe e.id
            repeat(e.chapterCount.toInt()) { n ->
                db.novel_chapterQueries.insert(
                    novelId = e.id,
                    url = "c/$n",
                    name = "C$n",
                    number = n.toDouble(),
                    volume = -1.0,
                    sourceOrder = n.toLong(),
                    dateUpload = 0,
                    dateFetch = 0,
                    read = false,
                    bookmark = false,
                    locator = null,
                    progress = 0.0,
                    lastRead = 0,
                    downloaded = false,
                )
            }
            e.categories.forEach { db.novel_categoriesQueries.insert(e.id, it) }
            e.tracks.forEach {
                db.novel_trackQueries.insert(
                    novelId = e.id,
                    trackerId = it.tracker,
                    remoteId = it.remoteId,
                    libraryId = null,
                    title = "T",
                    lastChapterRead = 3.0,
                    totalChapters = 10,
                    status = 1,
                    score = 7.0,
                    remoteUrl = "",
                    startDate = 0,
                    finishDate = 0,
                    private = false,
                )
            }
            e.details?.let { db.novel_external_idQueries.upsert(e.id, NovelBookPlace.DETAILS_PROVIDER, it) }
        }
    }
}
