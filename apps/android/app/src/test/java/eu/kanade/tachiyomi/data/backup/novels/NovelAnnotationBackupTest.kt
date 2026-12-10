package eu.kanade.tachiyomi.data.backup.novels

import eu.kanade.tachiyomi.data.backup.models.BackupNovel
import eu.kanade.tachiyomi.data.backup.models.BackupNovelAnnotation
import io.kotest.matchers.shouldBe
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.protobuf.ProtoBuf
import org.junit.jupiter.api.Test
import java.io.File

/**
 * `contracts/fixtures/novels/annotations/backup-cases.json`: `BackupNovelAnnotation` and `BackupNovel.19` byte for
 * byte, as iOS and desktop check them.
 */
@OptIn(ExperimentalSerializationApi::class)
class NovelAnnotationBackupTest {

    private val fixture: JsonObject = generateSequence(File(System.getProperty("user.dir")).absoluteFile) {
        it.parentFile
    }
        .map { File(it, "contracts/fixtures/novels/annotations/backup-cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    private fun JsonObject.text(name: String) = getValue(name).jsonPrimitive.content

    private fun JsonObject.annotation() = BackupNovelAnnotation(
        chapterUrl = text("chapterUrl"),
        locator = text("locator"),
        kind = getValue("kind").jsonPrimitive.long,
        color = getValue("color").jsonPrimitive.long,
        text = text("text"),
        note = text("note"),
        createdAt = getValue("createdAt").jsonPrimitive.long,
        updatedAt = getValue("updatedAt").jsonPrimitive.long,
    )

    private fun BackupNovelAnnotation.fields() =
        listOf(chapterUrl, locator, kind, color, text, note, createdAt, updatedAt)

    @OptIn(ExperimentalStdlibApi::class)
    @Test
    fun `annotations encode and decode byte for byte`() {
        val cases = fixture.getValue("annotations").jsonArray.map { it.jsonObject }
        cases.size shouldBe 3
        cases.forEach { case ->
            val want = case.getValue("annotation").jsonObject.annotation()
            val hex = case.text("hex")
            (case.text("name") to ProtoBuf.encodeToByteArray(BackupNovelAnnotation.serializer(), want).toHexString())
                .shouldBe(case.text("name") to hex)
            ProtoBuf.decodeFromByteArray(BackupNovelAnnotation.serializer(), hex.hexToByteArray()).fields() shouldBe
                want.fields()
        }
    }

    @OptIn(ExperimentalStdlibApi::class)
    @Test
    fun `a novel carries its annotations in field 19`() {
        val case = fixture.getValue("novel").jsonObject
        val annotations = case.getValue("annotations").jsonArray.map { it.jsonObject.annotation() }
        val novel = BackupNovel(
            source = case.text("source").toLong(),
            url = case.text("url"),
            title = case.text("title"),
            favorite = true,
            annotations = annotations,
        )
        ProtoBuf.encodeToByteArray(BackupNovel.serializer(), novel).toHexString() shouldBe case.text("hex")
        val decoded = ProtoBuf.decodeFromByteArray(BackupNovel.serializer(), case.text("hex").hexToByteArray())
        decoded.annotations.map { it.fields() } shouldBe annotations.map { it.fields() }
        (decoded.source to decoded.title) shouldBe (novel.source to novel.title)
    }
}
