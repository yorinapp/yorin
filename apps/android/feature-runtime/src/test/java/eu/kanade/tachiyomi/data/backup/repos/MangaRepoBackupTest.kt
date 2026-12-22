package eu.kanade.tachiyomi.data.backup.repos

import eu.kanade.tachiyomi.data.backup.MangaRepoBackup
import eu.kanade.tachiyomi.data.backup.media.MediaFixtureSummary
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupMangaRepo
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.protobuf.ProtoBuf
import okio.buffer
import okio.gzip
import okio.source
import org.junit.jupiter.api.Test
import yorin.account.SetupKeys
import java.io.File

/**
 * `ShioriExtras.mangaRepos` (field 7): `contracts/fixtures/backup/manga_repos_small.tachibk`, made by the iOS app,
 * against `manga_repos_expected.json`, and the restore merge cases in `manga_repos_cases.json`.
 */
class MangaRepoBackupTest {

    private val parser = ProtoBuf
    private val dir: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/backup") }
        .first { it.isDirectory }
    private val bytes: ByteArray =
        File(dir, "manga_repos_small.tachibk").source().gzip().buffer().use { it.readByteArray() }
    private val expected: JsonObject = Json.parseToJsonElement(File(dir, "manga_repos_expected.json").readText())
        .jsonObject["manga_repos_small"]!!.jsonObject

    private fun JsonObject.text(key: String) = this[key]?.jsonPrimitive?.content.orEmpty()

    @Test
    fun `decodes the repos`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        val extras = backup.shioriExtras!!
        val want = expected["extras"]!!.jsonObject
        extras.appId shouldBe want.text("appId")
        extras.formatVersion shouldBe want.text("formatVersion").toInt()
        extras.mangaRepos shouldBe want["mangaRepos"]!!.jsonArray.map {
            val repo = it.jsonObject
            BackupMangaRepo(url = repo.text("url"), name = repo.text("name"), kind = repo.text("kind"))
        }
        backup.backupExtensionStores shouldBe emptyList()
    }

    @Test
    fun `writes the same extras bytes back`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        val extrasOnly = parser.encodeToByteArray(
            Backup.serializer(),
            Backup(backupManga = emptyList(), shioriExtras = backup.shioriExtras),
        )
        extrasOnly.toList() shouldBe MediaFixtureSummary.fieldBytes(bytes, setOf(7700)).toList()
    }

    @Test
    fun `stock Mihon still reads the manga bytes`() {
        MediaFixtureSummary.sha256(MediaFixtureSummary.mangaFieldBytes(bytes)) shouldBe expected.text("mangaOnlySha256")
        MediaFixtureSummary.sha256(bytes) shouldBe expected.text("protobufSha256")
    }

    @Test
    fun `restore cases`() {
        val root = Json.parseToJsonElement(File(dir, "manga_repos_cases.json").readText()).jsonObject
        val cases = root["cases"]!!.jsonArray.map { it.jsonObject }
        (cases.size >= 5) shouldBe true
        fun pairs(value: JsonObject, key: String) =
            value[key]!!.jsonArray.map { it.jsonObject.text("url") to it.jsonObject.text("kind") }
        for (case in cases) {
            val local = pairs(case, "local")
            val backup = case["backup"]!!.jsonArray.map {
                val repo = it.jsonObject
                BackupMangaRepo(url = repo.text("url"), name = repo.text("name"), kind = repo.text("kind"))
            }
            val added = MangaRepoBackup.toRestore(
                backup = backup,
                local = local,
                runs = case["runs"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet(),
                key = { SetupKeys.normalize(it) ?: it.trim() },
            )
            val name = case.text("name")
            (name to added.map { it.url to it.kind }) shouldBe (name to pairs(case, "added"))
            (name to local + added.map { it.url to it.kind }) shouldBe (name to pairs(case, "result"))
        }
    }

    @Test
    fun `Android runs only yorin-js`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        val added = MangaRepoBackup.toRestore(
            backup.shioriExtras!!.mangaRepos,
            local = emptyList(),
            runs = MangaRepoBackup.RUNS,
            key = { SetupKeys.normalize(it) ?: it.trim() },
        )
        added.map { it.kind } shouldBe listOf("yorin-js")
    }
}
