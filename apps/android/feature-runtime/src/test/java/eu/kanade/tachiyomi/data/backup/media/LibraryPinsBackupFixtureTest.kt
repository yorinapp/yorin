package eu.kanade.tachiyomi.data.backup.media

import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupAnime
import eu.kanade.tachiyomi.data.backup.models.BackupCategory
import eu.kanade.tachiyomi.data.backup.models.BackupManga
import eu.kanade.tachiyomi.data.backup.models.BackupNovel
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.protobuf.ProtoBuf
import okio.buffer
import okio.gzip
import okio.source
import org.junit.jupiter.api.Test
import java.io.File

/**
 * `contracts/fixtures/backup/library_pins_small.tachibk` (made by iOS): pins on manga 7700, anime 7704 and novels
 * 7700, media category sections at 7700 (`contracts/fixtures/library/README.md`).
 */
class LibraryPinsBackupFixtureTest {

    private val parser = ProtoBuf
    private val dir: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/backup") }
        .first { it.isDirectory }
    private val bytes = File(dir, "library_pins_small.tachibk").source().gzip().buffer().use { it.readByteArray() }
    private val expected: JsonObject = Json.parseToJsonElement(File(dir, "library_pins_expected.json").readText())
        .jsonObject["library_pins_small"]!!.jsonObject

    @Test
    fun `decodes the pins and sections`() {
        MediaFixtureSummary.sha256(bytes) shouldBe expected["protobufSha256"]!!.jsonPrimitive.content
        MediaFixtureSummary.sha256(MediaFixtureSummary.mangaFieldBytes(bytes)) shouldBe
            expected["mangaOnlySha256"]!!.jsonPrimitive.content
        MediaFixtureSummary.topLevelFields(bytes) shouldBe
            expected["topLevelFields"]!!.jsonArray.map { it.jsonPrimitive.content.toInt() }
        summarize(parser.decodeFromByteArray(Backup.serializer(), bytes)) shouldBe JsonObject(
            expected.filterKeys { it in SUMMARY_KEYS },
        )
    }

    @Test
    fun `stock Mihon reads the manga and our model writes them back`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        val encoded = parser.encodeToByteArray(Backup.serializer(), backup)
        val again = parser.decodeFromByteArray(Backup.serializer(), encoded)
        summarize(again) shouldBe summarize(backup)
        val stock = parser.decodeFromByteArray(StockBackup.serializer(), MediaFixtureSummary.mangaFieldBytes(bytes))
        stock.backupManga.map { it.title } shouldBe listOf("Synthetic Manga", "Second Manga")
    }

    @Test
    fun `the field numbers on the wire`() {
        fun hex(b: ByteArray) = b.joinToString("") { "%02X".format(it) }
        hex(parser.encodeToByteArray(BackupManga.serializer(), BackupManga(source = 1, url = "/m", pinnedAt = 5)))
            .contains("A0E10305") shouldBe true
        hex(parser.encodeToByteArray(BackupAnime.serializer(), BackupAnime(source = 1, url = "/a", pinnedAt = 5)))
            .contains("C0E10305") shouldBe true
        hex(parser.encodeToByteArray(BackupNovel.serializer(), BackupNovel(source = 1, url = "/n", pinnedAt = 5)))
            .contains("A0E10305") shouldBe true
        val category = BackupCategory(name = "S", order = 0, section = "anime")
        hex(parser.encodeToByteArray(BackupCategory.serializer(), category))
            .contains("A2E10305616E696D65") shouldBe true
        // Not pinned and shared write nothing
        hex(parser.encodeToByteArray(BackupManga.serializer(), BackupManga(source = 1, url = "/m")))
            .contains("A0E103") shouldBe false
        hex(parser.encodeToByteArray(BackupCategory.serializer(), BackupCategory(name = "S", order = 0)))
            .contains("A2E103") shouldBe false
    }

    private fun summarize(backup: Backup): JsonElement = buildJsonObject {
        put(
            "manga",
            buildJsonArray {
                backupManga(backup.backupManga) { add(it) }
            },
        )
        put("mangaCategories", buildJsonArray { backup.backupCategories.forEach { add(category(it, false)) } })
        put(
            "media",
            buildJsonArray {
                backup.backupAnime.forEach {
                    add(
                        buildJsonObject {
                            put("kind", it.kind)
                            put("pinnedAt", it.pinnedAt)
                            put("title", it.title)
                            put("url", it.url)
                        },
                    )
                }
            },
        )
        put("mediaCategories", buildJsonArray { backup.backupAnimeCategories.forEach { add(category(it, true)) } })
        put("novelCategories", buildJsonArray { backup.backupNovelCategories.forEach { add(category(it, false)) } })
        put(
            "novels",
            buildJsonArray {
                backup.backupNovels.forEach {
                    add(
                        buildJsonObject {
                            put("pinnedAt", it.pinnedAt)
                            put("title", it.title)
                            put("url", it.url)
                        },
                    )
                }
            },
        )
    }

    private inline fun backupManga(list: List<BackupManga>, add: (JsonObject) -> Unit) = list.forEach {
        add(
            buildJsonObject {
                put("pinnedAt", it.pinnedAt)
                put("title", it.title)
                put("url", it.url)
            },
        )
    }

    private fun category(c: BackupCategory, withOrder: Boolean) = buildJsonObject {
        put("name", c.name)
        if (withOrder) put("order", c.order)
        put("section", c.section?.let(::JsonPrimitive) ?: JsonNull)
    }

    private companion object {
        val SUMMARY_KEYS = setOf("manga", "mangaCategories", "media", "mediaCategories", "novelCategories", "novels")
    }
}
