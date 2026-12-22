package eu.kanade.tachiyomi.data.backup

import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupQueueEntry
import kotlinx.serialization.decodeFromByteArray
import kotlinx.serialization.encodeToByteArray
import kotlinx.serialization.protobuf.ProtoBuf
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class BackupQueueTest {

    private val parser = ProtoBuf

    @Test
    fun `the queue round trips in order with its counts`() {
        val queue = listOf(
            BackupQueueEntry(1001, "/series/alpha", 4),
            BackupQueueEntry(1001, "/series/beta"),
            BackupQueueEntry(7, "/series/gamma", 20),
        )
        val bytes = parser.encodeToByteArray(Backup(backupManga = emptyList(), backupQueue = queue))
        assertEquals(queue, parser.decodeFromByteArray<Backup>(bytes).backupQueue)
    }

    @Test
    fun `a backup without the field has an empty queue`() {
        val bytes = parser.encodeToByteArray(Backup(backupManga = emptyList()))
        assertEquals(emptyList<BackupQueueEntry>(), parser.decodeFromByteArray<Backup>(bytes).backupQueue)
    }
}
