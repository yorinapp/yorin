package eu.kanade.tachiyomi.data.backup.repos

import eu.kanade.tachiyomi.data.backup.MangaRepoBackup
import eu.kanade.tachiyomi.data.backup.media.MediaFixtureSummary
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupMangaRepo
import eu.kanade.tachiyomi.data.backup.models.BackupMediaSourceRepo
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.feature.novels.runtime.NovelSourceManager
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
        (cases.size >= 10) shouldBe true
        fun pairs(value: JsonObject, key: String) =
            value[key]!!.jsonArray.map { it.jsonObject.text("url") to it.jsonObject.text("kind") }
        for (case in cases) {
            val local = pairs(case, "local")
            val backup = case["backup"]!!.jsonArray.map {
                val repo = it.jsonObject
                BackupMangaRepo(url = repo.text("url"), name = repo.text("name"), kind = repo.text("kind"))
            }
            val merged = MangaRepoBackup.merge(
                backup = backup,
                local = local,
                runs = case["runs"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet(),
                key = { SetupKeys.normalize(it) ?: it.trim() },
            )
            val added = merged.added
            val name = case.text("name")
            (name to added.map { it.url to it.kind }) shouldBe (name to pairs(case, "added"))
            val kept = case["kept"]!!.jsonArray.map {
                val repo = it.jsonObject
                BackupMangaRepo(url = repo.text("url"), name = repo.text("name"), kind = repo.text("kind"))
            }
            (name to merged.kept) shouldBe (name to kept)
            (name to local + added.map { it.url to it.kind }) shouldBe (name to pairs(case, "result"))
        }
    }

    @Test
    fun `Android runs yorin-js and aidoku lists`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        val added = MangaRepoBackup.toRestore(
            backup.shioriExtras!!.mangaRepos,
            local = emptyList(),
            runs = MangaRepoBackup.RUNS,
            key = { SetupKeys.normalize(it) ?: it.trim() },
        )
        added.map { it.kind } shouldBe listOf("yorin-js", "aidoku")
    }

    @Test
    fun `Android runs the step 3 and step 4 kinds and keeps a kind it does not know`() {
        val kinds = listOf("paperback", "mana", "suwatte", "seanime", "ireader", "kotatsu", "shosetsu")
        val backup = (kinds + "example-future").map {
            BackupMangaRepo(url = "https://example.test/$it/repo", name = "", kind = it)
        }
        val merged = MangaRepoBackup.merge(backup, emptyList(), MangaRepoBackup.RUNS) { it }
        merged.added.map { it.kind } shouldBe kinds
        merged.kept.map { it.kind } shouldBe listOf("example-future")
    }

    @Test
    fun `an IReader repository in the shim list and the JVM list is written once`() {
        val repos = listOf(
            BackupMangaRepo(url = "https://example.test/ireader/index.min.json", kind = MangaRepoBackup.IREADER),
            BackupMangaRepo(url = "https://EXAMPLE.test/ireader/index.min.json", kind = MangaRepoBackup.IREADER),
        )
        MangaRepoBackup.distinct(repos) { SetupKeys.normalize(it) ?: it.trim() } shouldBe repos.take(1)
    }

    @Test
    fun `older layouts still read`() {
        val root = Json.parseToJsonElement(File(dir, "repo_layout_cases.json").readText()).jsonObject
        fun manga(value: JsonObject, key: String) = value[key]!!.jsonArray.map {
            val repo = it.jsonObject
            BackupMangaRepo(url = repo.text("url"), name = repo.text("name"), kind = repo.text("kind"))
        }
        for (case in root["lift"]!!.jsonArray.map { it.jsonObject }) {
            val name = case.text("name")
            val extras = case["extras"]!!.jsonObject
            val media = extras["mediaSourceRepos"]!!.jsonArray.map {
                val repo = it.jsonObject
                BackupMediaSourceRepo(url = repo.text("url"), name = repo.text("name"), kind = repo.text("kind"))
            }
            val (mangaRepos, mediaRepos) = MangaRepoBackup.lift(manga(extras, "mangaRepos"), media)
            val expect = case["expect"]!!.jsonObject
            (name to mangaRepos) shouldBe (name to manga(expect, "mangaRepos"))
            (name to mediaRepos.map { it.url to it.kind }) shouldBe
                (
                    name to
                        expect["mediaSourceRepos"]!!.jsonArray.map {
                            it.jsonObject.text("url") to it.jsonObject.text("kind")
                        }
                    )
        }
        for (case in root["novelIndex"]!!.jsonArray.map { it.jsonObject }) {
            val ireader = NovelSourceManager.isIReaderIndex("https://example.org/index.json", case.text("body"))
            (case.text("name") to ireader) shouldBe (case.text("name") to (case.text("expect") == "ireader"))
        }
    }
}
