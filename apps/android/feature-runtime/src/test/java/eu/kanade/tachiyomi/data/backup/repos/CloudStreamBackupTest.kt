package eu.kanade.tachiyomi.data.backup.repos

import eu.kanade.tachiyomi.data.backup.CloudStreamBackup
import eu.kanade.tachiyomi.data.backup.media.MediaFixtureSummary
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamExtension
import eu.kanade.tachiyomi.data.backup.models.BackupCloudStreamRepo
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.feature.media.cloudstream.CloudStreamAddonSync
import mihon.feature.media.cloudstream.CloudStreamExtension
import mihon.feature.media.cloudstream.CloudStreamRepo
import okio.buffer
import okio.gzip
import okio.sink
import okio.source
import org.junit.jupiter.api.Test
import java.io.File

/**
 * CloudStream repositories (top-level 7705): `contracts/fixtures/backup/cloudstream_small.tachibk`, made here (the
 * manga records of `manga_repos_small` followed by 7705), against `cloudstream_expected.json`, and the restore merge
 * cases in `cloudstream_cases.json`. Missing fixture files are written; delete them to regenerate.
 */
class CloudStreamBackupTest {

    private val parser = ProtoBuf
    private val dir: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/backup") }
        .first { it.isDirectory }
    private val json = Json { prettyPrint = true }

    private fun JsonObject.text(key: String) = this[key]?.jsonPrimitive?.content.orEmpty()

    private fun fixtureBytes(): ByteArray {
        val mangaRepos = File(dir, "manga_repos_small.tachibk").source().gzip().buffer().use { it.readByteArray() }
        val manga = MediaFixtureSummary.mangaFieldBytes(mangaRepos)
        return manga + parser.encodeToByteArray(
            Backup.serializer(),
            Backup(backupManga = emptyList(), backupCloudStreamRepos = REPOS),
        )
    }

    private fun summary(bytes: ByteArray): JsonElement {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        return JsonObject(
            mapOf(
                "cloudstream_small" to JsonObject(
                    mapOf(
                        "protobufSha256" to JsonPrimitive(MediaFixtureSummary.sha256(bytes)),
                        "mangaOnlySha256" to
                            JsonPrimitive(MediaFixtureSummary.sha256(MediaFixtureSummary.mangaFieldBytes(bytes))),
                        "mangaTitles" to JsonArray(backup.backupManga.map { JsonPrimitive(it.title) }),
                        "topLevelFields" to
                            JsonArray(MediaFixtureSummary.topLevelFields(bytes).map { JsonPrimitive(it) }),
                        "cloudStreamRepos" to JsonArray(
                            backup.backupCloudStreamRepos.map { repo ->
                                JsonObject(
                                    mapOf(
                                        "url" to JsonPrimitive(repo.url),
                                        "name" to JsonPrimitive(repo.name),
                                        "extensions" to JsonArray(
                                            repo.extensions.map {
                                                JsonObject(
                                                    mapOf(
                                                        "internalName" to JsonPrimitive(it.internalName),
                                                        "name" to JsonPrimitive(it.name),
                                                    ),
                                                )
                                            },
                                        ),
                                    ),
                                )
                            },
                        ),
                    ),
                ),
            ),
        )
    }

    @Test
    fun `golden fixture matches`() {
        val bytes = fixtureBytes()
        val file = File(dir, "cloudstream_small.tachibk")
        if (!file.exists()) file.sink().gzip().buffer().use { it.write(bytes) }
        file.source().gzip().buffer().use { it.readByteArray() }.toList() shouldBe bytes.toList()

        val expectedFile = File(dir, "cloudstream_expected.json")
        val summary = summary(bytes)
        if (!expectedFile.exists()) {
            expectedFile.writeText(
                json.encodeToString(JsonElement.serializer(), summary) + "\n",
            )
        }
        Json.parseToJsonElement(expectedFile.readText()) shouldBe summary
    }

    @Test
    fun `decodes the repositories and writes the same bytes back`() {
        val bytes = File(dir, "cloudstream_small.tachibk").source().gzip().buffer().use { it.readByteArray() }
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        backup.backupCloudStreamRepos shouldBe REPOS
        backup.shioriExtras shouldBe null
        val only = parser.encodeToByteArray(
            Backup.serializer(),
            Backup(backupManga = emptyList(), backupCloudStreamRepos = backup.backupCloudStreamRepos),
        )
        only.toList() shouldBe MediaFixtureSummary.fieldBytes(bytes, setOf(7705)).toList()
    }

    @Test
    fun `stock Mihon still reads the manga bytes`() {
        val expected = Json.parseToJsonElement(File(dir, "manga_repos_expected.json").readText())
            .jsonObject["manga_repos_small"]!!.jsonObject
        MediaFixtureSummary.sha256(MediaFixtureSummary.mangaFieldBytes(fixtureBytes())) shouldBe
            expected.text("mangaOnlySha256")
    }

    @Test
    fun `only installed extensions go in the backup`() {
        val saved = listOf(
            CloudStreamRepo(
                url = "https://example.org/cloudstream/repo.json",
                name = "Example Repo",
                extensions = listOf(
                    CloudStreamExtension("ExampleProvider", "Example Provider", version = 3, installedVersion = 2),
                    CloudStreamExtension("ExampleNotInstalled", version = 1),
                ),
            ),
        )
        CloudStreamBackup.toBackup(saved) shouldBe listOf(
            BackupCloudStreamRepo(
                url = "https://example.org/cloudstream/repo.json",
                name = "Example Repo",
                extensions = listOf(BackupCloudStreamExtension("ExampleProvider", "Example Provider")),
            ),
        )
    }

    @Test
    fun `restore cases`() {
        val root = Json.parseToJsonElement(File(dir, "cloudstream_cases.json").readText()).jsonObject
        val cases = root["cases"]!!.jsonArray.map { it.jsonObject }
        (cases.size >= 5) shouldBe true
        fun names(value: JsonObject, key: String) =
            value[key]?.jsonArray?.map { it.jsonPrimitive.content }.orEmpty()
        for (case in cases) {
            val local = case["local"]!!.jsonArray.map { item ->
                val repo = item.jsonObject
                CloudStreamRepo(
                    url = repo.text("url"),
                    name = repo.text("name"),
                    extensions = names(repo, "installed").map { CloudStreamExtension(it, installedVersion = 1) } +
                        names(repo, "listed").map { CloudStreamExtension(it) },
                )
            }
            val backup = case["backup"]!!.jsonArray.map { item ->
                val repo = item.jsonObject
                BackupCloudStreamRepo(
                    url = repo.text("url"),
                    name = repo.text("name"),
                    extensions = repo["extensions"]!!.jsonArray.map {
                        BackupCloudStreamExtension(it.jsonObject.text("internalName"), it.jsonObject.text("name"))
                    },
                )
            }
            val merged = CloudStreamBackup.merge(local, backup)
            val want = case["result"]!!.jsonArray.map { item ->
                val repo = item.jsonObject
                Triple(repo.text("url"), repo.text("name"), names(repo, "installed"))
            }
            val name = case.text("name")
            val got = merged.map { repo ->
                Triple(repo.url, repo.name, repo.extensions.filter { it.installed }.map { it.internalName })
            }
            (name to got) shouldBe (name to want)
        }
    }

    @Test
    fun `a restored repository is reinstalled once the add-on lists it`() {
        val restored = CloudStreamBackup.merge(emptyList(), REPOS)
        // A fresh add-on, given the repository by reconcile: it lists the extensions, none installed
        val remote = listOf(
            CloudStreamRepo(
                url = "https://example.org/cloudstream/repo.json",
                extensions = listOf(
                    CloudStreamExtension("ExampleProvider", version = 4),
                    CloudStreamExtension("ExampleAnime", version = 2),
                    CloudStreamExtension("ExampleUnused", version = 1),
                ),
            ),
            CloudStreamRepo(url = "https://example.org/cs-empty/repo.json"),
        )
        CloudStreamAddonSync.toReinstall(restored, remote) shouldBe listOf(
            "https://example.org/cloudstream/repo.json" to "ExampleProvider",
            "https://example.org/cloudstream/repo.json" to "ExampleAnime",
        )
        restored.flatMap { it.extensions }.any { it.hasUpdate } shouldBe false
    }

    private companion object {
        val REPOS = listOf(
            BackupCloudStreamRepo(
                url = "https://example.org/cloudstream/repo.json",
                name = "Example Repo",
                extensions = listOf(
                    BackupCloudStreamExtension("ExampleProvider", "Example Provider"),
                    BackupCloudStreamExtension("ExampleAnime", "Example Anime"),
                ),
            ),
            BackupCloudStreamRepo(url = "https://example.org/cs-empty/repo.json", name = ""),
        )
    }
}
