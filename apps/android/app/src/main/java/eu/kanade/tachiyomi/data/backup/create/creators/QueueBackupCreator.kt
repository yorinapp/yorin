package eu.kanade.tachiyomi.data.backup.create.creators

import dev.zacsweers.metro.Inject
import eu.kanade.tachiyomi.data.backup.models.BackupQueueEntry
import mihon.feature.common.utils.parseSeriesKey
import mihon.feature.queue.BingeQueue

@Inject
class QueueBackupCreator(private val queue: BingeQueue) {

    operator fun invoke(): List<BackupQueueEntry> {
        val counts = queue.counts()
        return queue.get().mapNotNull { key ->
            parseSeriesKey(key)?.let { (source, url) -> BackupQueueEntry(source, url, counts[key]) }
        }
    }
}
