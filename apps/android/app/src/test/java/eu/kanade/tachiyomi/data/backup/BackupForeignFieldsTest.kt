package eu.kanade.tachiyomi.data.backup

import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupManga
import eu.kanade.tachiyomi.data.backup.models.BackupSource
import io.kotest.matchers.shouldBe
import kotlinx.serialization.Serializable
import kotlinx.serialization.protobuf.ProtoBuf
import kotlinx.serialization.protobuf.ProtoNumber
import okio.Buffer
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.io.IOException

/**
 * A fork can write another type at a number this app declares, which used to fail the whole restore as corrupted.
 * The mirrors below are synthetic schemas of such a fork.
 */
class BackupForeignFieldsTest {

    private val parser = ProtoBuf

    @Serializable
    private class ForeignChapter(
        @ProtoNumber(1) val url: String,
        @ProtoNumber(2) val name: String,
        // Ours is a varint
        @ProtoNumber(10) val sourceOrder: String = "ten",
        // Ours is a boolean
        @ProtoNumber(4) val read: String = "yes",
    )

    @Serializable
    private class ForeignManga(
        @ProtoNumber(1) val source: Long,
        @ProtoNumber(2) val url: String,
        @ProtoNumber(3) val title: String,
        // Ours is an int
        @ProtoNumber(8) val status: String,
        // Ours is a long
        @ProtoNumber(13) val dateAdded: List<String>,
        // Ours is a repeated message
        @ProtoNumber(16) val chapters: List<ForeignChapter>,
        // Ours is a boolean
        @ProtoNumber(100) val favorite: ForeignChapter? = null,
    )

    @Serializable
    private class ForeignBackup(
        @ProtoNumber(1) val backupManga: List<ForeignManga>,
        // Ours is a list of sources
        @ProtoNumber(101) val backupSources: Long = 5,
    )

    private fun foreignManga() = ForeignManga(
        source = 7,
        url = "/series/1",
        title = "Title",
        status = "ongoing",
        dateAdded = listOf("today"),
        chapters = listOf(ForeignChapter("/c/1", "Chapter 1"), ForeignChapter("/c/2", "Chapter 2")),
        favorite = ForeignChapter("/x", "x"),
    )

    @Test
    fun `an entry with foreign types at our numbers restores with the rest intact`() {
        val bytes = parser.encodeToByteArray(ForeignManga.serializer(), foreignManga())
        assertThrows<kotlinx.serialization.SerializationException> {
            parser.decodeFromByteArray(BackupManga.serializer(), bytes)
        }

        val reader = BackupReader(Buffer().write(entryBytes(bytes)), parser)
        reader.nextEntry() shouldBe true
        val manga = reader.readEntry()

        manga.source shouldBe 7L
        manga.url shouldBe "/series/1"
        manga.title shouldBe "Title"
        manga.status shouldBe 0
        manga.favorite shouldBe true
        manga.chapters.map { it.url } shouldBe listOf("/c/1", "/c/2")
        manga.chapters.map { it.name } shouldBe listOf("Chapter 1", "Chapter 2")
        manga.chapters.map { it.sourceOrder } shouldBe listOf(0L, 0L)
        manga.chapters.map { it.read } shouldBe listOf(false, false)
    }

    @Test
    fun `metadata with a foreign type at one of our numbers decodes`() {
        val rest = parser.encodeToByteArray(
            ForeignBackup.serializer(),
            ForeignBackup(backupManga = emptyList()),
        )
        val file = entryBytes(parser.encodeToByteArray(ForeignManga.serializer(), foreignManga())) + rest

        val reader = BackupReader(Buffer().write(file), parser)
        while (reader.nextEntry()) reader.skipEntry()
        val metadata = reader.readMetadata()

        metadata.backupSources shouldBe emptyList()
    }

    @Test
    fun `our own encoding is not touched`() {
        val manga = BackupManga(source = 1, url = "/a", title = "A", status = 2)
        val bytes = parser.encodeToByteArray(BackupManga.serializer(), manga)

        dropMismatchedFields(BackupManga.serializer().descriptor, bytes) shouldBe bytes
    }

    @Test
    fun `a nested message that does not parse is dropped, not an error`() {
        // field 1 of the backup (a manga), length 2, holding a varint that never ends
        val bytes = byteArrayOf(0x0A, 0x02, 0x08, 0x80.toByte())

        dropMismatchedFields(Backup.serializer().descriptor, bytes) shouldBe byteArrayOf()
    }

    @Test
    fun `a field missing from a foreign entry takes its default`() {
        val bytes = parser.encodeToByteArray(BackupSource.serializer(), BackupSource(name = "only a name"))
        // sourceId at 2 is absent
        val source = parser.decodeFromByteArray(BackupSource.serializer(), bytes)

        source.sourceId shouldBe 0L
    }

    @Test
    fun `malformed bytes are still corrupted`() {
        val reader = BackupReader(Buffer().write(entryBytes(byteArrayOf(0x08, 0x80.toByte()))), parser)
        reader.nextEntry() shouldBe true
        assertThrows<IOException> { reader.readEntry() }
    }

    // Field 1 of the backup, length-delimited
    private fun entryBytes(entry: ByteArray): ByteArray {
        val buffer = Buffer()
        buffer.writeByte(0x0a)
        var length = entry.size
        while (length >= 0x80) {
            buffer.writeByte((length and 0x7f) or 0x80)
            length = length ushr 7
        }
        buffer.writeByte(length)
        buffer.write(entry)
        return buffer.readByteArray()
    }
}
