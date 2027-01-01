package eu.kanade.tachiyomi.data.backup.novels

import eu.kanade.tachiyomi.data.backup.BackupReader
import eu.kanade.tachiyomi.data.backup.BackupWriter
import eu.kanade.tachiyomi.data.backup.create.creators.NovelBackupCreator
import eu.kanade.tachiyomi.data.backup.media.MediaFixtureSummary
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupAnimeSource
import eu.kanade.tachiyomi.data.backup.models.BackupNovel
import eu.kanade.tachiyomi.data.backup.restore.restorers.NovelRestorer
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.protobuf.ProtoBuf
import okio.Buffer
import okio.buffer
import okio.gzip
import okio.source
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/backup/novels_small.tachibk`, made by the desktop app, against its answer key. */
class NovelBackupFixtureTest {

    private val parser = ProtoBuf
    private val dir: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/backup") }
        .first { it.isDirectory }
    private val bytes: ByteArray = File(dir, "novels_small.tachibk").source().gzip().buffer().use { it.readByteArray() }
    private val expected: JsonObject =
        Json.parseToJsonElement(File(dir, "novels_expected.json").readText()).jsonObject["novels_small"]!!.jsonObject

    @Test
    fun `decodes to the expected model`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        summarize(backup) shouldBe normalize(expected)
    }

    @Test
    fun `the streaming reader reads the same model`() {
        val reader = BackupReader(Buffer().write(bytes), parser)
        var manga = 0
        while (reader.nextEntry()) {
            reader.readEntry()
            manga++
        }
        val backup = reader.readMetadata()
        manga shouldBe expected["mangaCount"]!!.jsonPrimitive.content.toInt()
        summarize(backup, manga) shouldBe normalize(expected)
    }

    @Test
    fun `stock Mihon still reads the manga bytes`() {
        MediaFixtureSummary.sha256(MediaFixtureSummary.mangaFieldBytes(bytes)) shouldBe
            expected["mangaOnlySha256"]!!.jsonPrimitive.content
    }

    @Test
    fun `novels round trip through the writer and the reader`() {
        val backup = parser.decodeFromByteArray(Backup.serializer(), bytes)
        val buffer = Buffer()
        val writer = BackupWriter(buffer, parser)
        backup.backupNovels.forEach { writer.writeNovelEntry(it) }
        writer.writeMetadata(
            Backup(
                backupManga = emptyList(),
                backupNovelCategories = backup.backupNovelCategories,
                backupNovelSources = backup.backupNovelSources,
                shioriExtras = backup.shioriExtras,
            ),
        )
        val again = parser.decodeFromByteArray(Backup.serializer(), buffer.readByteArray())
        summarize(again, manga = backup.backupManga.size) shouldBe summarize(backup)
    }

    @Test
    fun `volume names and numbers follow the desktop`() {
        NovelBackupCreator.volumeName(-1.0) shouldBe ""
        NovelBackupCreator.volumeName(2.0) shouldBe "2"
        NovelBackupCreator.volumeName(2.5) shouldBe "2.5"
        NovelRestorer.volumeNumber("") shouldBe -1.0
        NovelRestorer.volumeNumber("2") shouldBe 2.0
        NovelRestorer.volumeNumber("Volume 2") shouldBe 2.0
        NovelRestorer.volumeNumber("Vol. 2.5") shouldBe 2.5
        NovelBackupCreator.isRemote("https://novels.example/c.jpg") shouldBe true
        NovelBackupCreator.isRemote("/data/cover.jpg") shouldBe false
        NovelBackupCreator.isRemote("C:\\cover.jpg") shouldBe false
        NovelBackupCreator.isRemote("file:///x") shouldBe false
    }

    private fun summarize(backup: Backup, manga: Int = backup.backupManga.size): JsonElement = normalize(
        buildJsonObject {
            put(
                "extras",
                backup.shioriExtras?.let { x ->
                    buildJsonObject {
                        put("appId", JsonPrimitive(x.appId))
                        put("formatVersion", JsonPrimitive(x.formatVersion))
                        put("mediaSourceRepos", JsonPrimitive(x.mediaSourceRepos.size))
                        put(
                            "novelRepos",
                            JsonArray(
                                x.novelRepos.map {
                                    buildJsonObject {
                                        put("name", JsonPrimitive(it.name))
                                        put("url", JsonPrimitive(it.url))
                                    }
                                },
                            ),
                        )
                    }
                } ?: JsonNull,
            )
            put("mangaCount", JsonPrimitive(manga))
            put("mangaOnlySha256", expected["mangaOnlySha256"]!!)
            put("mangaTitles", expected["mangaTitles"]!!)
            put(
                "novelCategories",
                JsonArray(
                    backup.backupNovelCategories.map {
                        buildJsonObject {
                            put("flags", JsonPrimitive(it.flags))
                            put("id", JsonPrimitive(it.id))
                            put("name", JsonPrimitive(it.name))
                            put("order", JsonPrimitive(it.order))
                        }
                    },
                ),
            )
            put("novelSources", JsonArray(backup.backupNovelSources.map(::source)))
            put("novels", JsonArray(backup.backupNovels.map(::novel)))
        },
    )

    private fun source(s: BackupAnimeSource) = buildJsonObject {
        put("id", JsonPrimitive(s.sourceId.toString()))
        put("name", JsonPrimitive(s.name))
    }

    private fun novel(n: BackupNovel) = buildJsonObject {
        put("artist", n.artist?.let(::JsonPrimitive) ?: JsonNull)
        put("author", n.author?.let(::JsonPrimitive) ?: JsonNull)
        put("categories", JsonArray(n.categories.map(::JsonPrimitive)))
        put(
            "chapters",
            JsonArray(
                n.chapters.map { c ->
                    buildJsonObject {
                        put("bookmark", JsonPrimitive(c.bookmark))
                        put("dateFetch", JsonPrimitive(c.dateFetch))
                        put("dateUpload", JsonPrimitive(c.dateUpload))
                        put("lastRead", JsonPrimitive(c.lastRead))
                        put("locator", c.locator?.let(::JsonPrimitive) ?: JsonNull)
                        put("name", JsonPrimitive(c.name))
                        put("number", JsonPrimitive(c.number))
                        put("progress", JsonPrimitive(c.progress))
                        put("read", JsonPrimitive(c.read))
                        put("url", JsonPrimitive(c.url))
                        put("volume", JsonPrimitive(c.volume))
                    }
                },
            ),
        )
        put("coverUrl", n.coverUrl?.let(::JsonPrimitive) ?: JsonNull)
        put("dateAdded", JsonPrimitive(n.dateAdded))
        put("description", n.description?.let(::JsonPrimitive) ?: JsonNull)
        put(
            "externalIds",
            JsonArray(
                n.externalIds.map {
                    buildJsonObject {
                        put("provider", JsonPrimitive(it.provider))
                        put("value", JsonPrimitive(it.value))
                    }
                },
            ),
        )
        put("favorite", JsonPrimitive(n.favorite))
        put("genres", JsonArray(n.genres.map(::JsonPrimitive)))
        put(
            "history",
            JsonArray(
                n.history.map {
                    buildJsonObject {
                        put("lastRead", JsonPrimitive(it.lastRead))
                        put("readDuration", JsonPrimitive(it.readDuration))
                        put("url", JsonPrimitive(it.url))
                    }
                },
            ),
        )
        put("kind", JsonPrimitive(n.kind))
        put("source", JsonPrimitive(n.source.toString()))
        put("status", JsonPrimitive(n.status))
        put("title", JsonPrimitive(n.title))
        put(
            "tracks",
            JsonArray(
                n.tracks.map {
                    buildJsonObject {
                        put("finishedReadingDate", JsonPrimitive(it.finishedWatchingDate))
                        put("lastChapterRead", JsonPrimitive(it.lastEpisodeSeen))
                        put("libraryId", JsonPrimitive(it.libraryId))
                        put("private", JsonPrimitive(it.private))
                        put("remoteId", JsonPrimitive(it.mediaId))
                        put("score", JsonPrimitive(it.score))
                        put("startedReadingDate", JsonPrimitive(it.startedWatchingDate))
                        put("status", JsonPrimitive(it.status))
                        put("syncId", JsonPrimitive(it.syncId))
                        put("title", JsonPrimitive(it.title))
                        put("totalChapters", JsonPrimitive(it.totalEpisodes))
                        put("trackingUrl", JsonPrimitive(it.trackingUrl))
                    }
                },
            ),
        )
        put("url", JsonPrimitive(n.url))
        put("viewerFlags", JsonPrimitive(n.viewerFlags))
    }

    private fun normalize(e: JsonElement): JsonElement = MediaFixtureSummary.normalize(e)
}
