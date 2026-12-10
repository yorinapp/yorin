package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelAnnotation
import shiori.domain.novel.model.RestoredNovel
import java.io.File

/**
 * `contracts/fixtures/novels/annotations/merge-cases.json` (the restore merge, as iOS and desktop check it) and the
 * repository the reader uses.
 */
class NovelAnnotationRepositoryTest {

    private val root: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/annotations") }
        .first { it.isDirectory }

    private fun JsonObject.annotation() = NovelAnnotation(
        id = -1,
        novelId = -1,
        chapterUrl = getValue("chapterUrl").jsonPrimitive.content,
        locator = getValue("locator").jsonPrimitive.content,
        kind = getValue("kind").jsonPrimitive.long,
        color = getValue("color").jsonPrimitive.long,
        text = getValue("text").jsonPrimitive.content,
        note = getValue("note").jsonPrimitive.content,
        createdAt = getValue("createdAt").jsonPrimitive.long,
        updatedAt = getValue("updatedAt").jsonPrimitive.long,
    )

    private fun JsonObject.annotations(name: String) = getValue(name).jsonArray.map { it.jsonObject.annotation() }

    /** Every row of [novelId], ids cleared, sorted as the fixture lists them. */
    private suspend fun NovelDatabase.rows(novelId: Long) = novel_annotationQueries.getForBackup(novelId)
        .awaitAsList()
        .map { it.toDomain().copy(id = -1, novelId = -1) }
        .sortedWith(compareBy({ it.chapterUrl }, { it.locator }, { it.kind }))

    @Test
    fun `merge cases restore by the rules`() = runTest {
        val cases = Json.parseToJsonElement(File(root, "merge-cases.json").readText())
            .jsonObject.getValue("cases").jsonArray.map { it.jsonObject }
        (cases.size >= 9) shouldBe true
        cases.forEach { case ->
            val name = case.getValue("name").jsonPrimitive.content
            val db = inMemoryNovelDatabase()
            val novelId = NovelRepositoryImpl(db).save(Novel.create(4242, "/novel/quiet-tower", "The Quiet Tower")).id
            case.annotations("local").forEach {
                db.novel_annotationQueries.insert(
                    novelId, it.chapterUrl, it.locator, it.kind, it.color, it.text, it.note, it.createdAt, it.updatedAt,
                )
            }
            val added = NovelAnnotationRepositoryImpl(db).restore(novelId, case.annotations("backup"))
            Pair(name, added) shouldBe Pair(name, case.getValue("added").jsonPrimitive.int)
            Pair(name, db.rows(novelId)) shouldBe Pair(name, case.annotations("expected"))
        }
    }

    @Test
    fun `a restored novel brings its annotations`() = runTest {
        val db = inMemoryNovelDatabase()
        val novels = NovelRepositoryImpl(db)
        val annotations = NovelAnnotationRepositoryImpl(db)
        val restore = NovelRestoreRepositoryImpl(db, novels, NovelTrackRepositoryImpl(db), annotations)
        val wanted = Json.parseToJsonElement(File(root, "backup-cases.json").readText())
            .jsonObject.getValue("novel").jsonObject.annotations("annotations")
        val entry = RestoredNovel(
            novel = Novel.create(4242, "/novel/quiet-tower", "The Quiet Tower").copy(favorite = true),
            externalIds = emptyMap(),
            chapters = emptyList(),
            categoryIds = emptyList(),
            history = emptyList(),
            tracks = emptyList(),
            annotations = wanted,
        )
        val id = restore.restore(listOf(entry)).single()
        restore.restore(listOf(entry))

        annotations.getForBackup(id).map { it.copy(id = -1, novelId = -1) } shouldBe wanted
    }

    @Test
    fun `saving upserts by key, clamps, lists by chapter and deletes`() = runTest {
        val db = inMemoryNovelDatabase()
        val novelId = NovelRepositoryImpl(db).save(Novel.create(1, "/n", "N")).id
        val repo = NovelAnnotationRepositoryImpl(db)
        val locator = """{"v":1,"b":2,"o":0}"""
        val highlight = NovelAnnotation.create(novelId, "/c/1", locator, NovelAnnotation.KIND_HIGHLIGHT, color = 1)

        val first = repo.save(highlight, now = 100)
        (first.createdAt to first.updatedAt) shouldBe (100L to 100L)

        val again = repo.save(
            highlight.copy(color = 9, note = "a note", text = "夜".repeat(NovelAnnotation.MAX_TEXT_LENGTH + 5)),
            now = 200,
        )
        again.id shouldBe first.id
        listOf(again.createdAt, again.updatedAt, again.color) shouldBe listOf(100L, 200L, 3L)
        again.text.codePointCount(0, again.text.length) shouldBe NovelAnnotation.MAX_TEXT_LENGTH

        val bookmark = repo.save(NovelAnnotation.create(novelId, "/c/1", locator), now = 300)
        bookmark.id shouldNotBe first.id
        repo.save(bookmark.copy(chapterUrl = "/c/2"), now = 400).chapterUrl shouldBe "/c/2"

        repo.getByNovelId(novelId).size shouldBe 2
        repo.getByNovelId(novelId, "/c/1").map { it.id } shouldBe listOf(first.id)
        repo.delete(first.id)
        repo.getByNovelId(novelId, "/c/1") shouldBe emptyList()
    }
}
