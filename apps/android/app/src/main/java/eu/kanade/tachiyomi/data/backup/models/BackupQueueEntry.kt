package eu.kanade.tachiyomi.data.backup.models

import kotlinx.serialization.Serializable
import kotlinx.serialization.protobuf.ProtoNumber

/** One Binge queue series, in queue order, with the Reading plan's chapters a day when it has one. */
@Serializable
data class BackupQueueEntry(
    @ProtoNumber(1) val source: Long,
    @ProtoNumber(2) val url: String,
    @ProtoNumber(3) val dailyCount: Int? = null,
)
