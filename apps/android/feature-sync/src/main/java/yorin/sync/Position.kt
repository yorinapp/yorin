package yorin.sync

import java.util.Locale

/*
 * "Continue from page 23 - iPhone" / "Continue at 12:31 - iPad": the latest position on any device and the device
 * that set it, offered when another device set it (iOS AppDatabase.latestReadingPosition in SyncPosition.swift,
 * latestWatchPosition in MediaSyncApply.swift, ReadingPositionSync.hint / WatchPositionSync.hint; port of
 * apps/desktop/crates/yorin-sync/src/position.rs). The query is the app's: it hands over the row of the entry's
 * latest `lastPage` / `position` change, joined with the device recorded for that key.
 */

/** A position another device set (`SyncPositionSchema.Entry`). */
data class PositionEntry(val device: SyncPositionDevice?, val updatedAt: Millis) {
    companion object {
        fun fromRow(deviceId: String, deviceName: String, updatedAt: Millis) = PositionEntry(
            deviceId.takeIf { it.isNotEmpty() }?.let { SyncPositionDevice(it, deviceName) },
            updatedAt,
        )
    }
}

/**
 * The device behind a position stamped at [stamp]: another device's when the recorded [entry] is for that same
 * change, else this device ([local]). Null when the position never changed (`SyncPositionSchema.device`).
 */
fun positionDevice(entry: PositionEntry?, stamp: Millis, local: SyncPositionDevice?): SyncPositionDevice? {
    if (stamp <= 0) return null
    return if (entry != null && entry.updatedAt == stamp) entry.device else local
}

/** Another device's position, as the detail page offers it. */
data class PositionHint(
    /** `chapters._id` or `media_episode._id`. */
    val chapterOrEpisodeId: Long,
    /** The chapter's or episode's name. */
    val name: String,
    /** The episode number (media only). */
    val episodeNumber: Double?,
    /** "Continue from page 23 · iPhone" or "Continue at 12:31 · iPad", without a "· 5 min ago". */
    val label: String,
    /** The zero-based page index or milliseconds into the episode. */
    val position: Long,
    val deviceId: String,
    /** "another device" when the device sent no name, as iOS. */
    val deviceName: String,
    val updatedAtMs: Millis,
)

/**
 * The entry's latest position change with the device recorded for it (`sync_position_devices` row, all three
 * device fields null when there is none).
 */
data class PositionRow(
    val id: Long,
    val name: String,
    /** Episode number, media only. */
    val number: Double?,
    /** `chapters.last_page_read` or `media_episode.position_ms`. */
    val position: Long,
    /** `chapters.read` or `media_episode.seen`. */
    val finished: Boolean,
    /** The change's time in `sync_changes` / `media_sync_changes`. */
    val stampMs: Millis,
    val deviceId: String?,
    val deviceName: String?,
    val deviceAt: Millis?,
)

/**
 * The manga's latest reading position when another device set it, in a chapter not read, past its first page
 * (`ReadingPositionSync.hint`). [ownInstallId] is this install, never offered to itself.
 */
fun mangaPositionHint(row: PositionRow?, ownInstallId: String): PositionHint? {
    row ?: return null
    val device = otherDevice(row, ownInstallId) ?: return null
    if (row.finished || row.position <= 0) return null
    val name = displayName(device)
    return PositionHint(
        row.id,
        row.name,
        null,
        "Continue from page ${row.position + 1} · $name",
        row.position,
        device.id,
        name,
        row.stampMs,
    )
}

/** The entry's latest watch position when another device set it, in an episode not seen, at least 5 s in. */
fun mediaPositionHint(row: PositionRow?, ownInstallId: String): PositionHint? {
    row ?: return null
    val device = otherDevice(row, ownInstallId) ?: return null
    if (row.finished || row.position < 5000) return null
    val name = displayName(device)
    return PositionHint(
        row.id,
        row.name,
        row.number,
        "Continue at ${watchClock(row.position)} · $name",
        row.position,
        device.id,
        name,
        row.stampMs,
    )
}

/**
 * The novel's latest reading position when another device set it, in a chapter not read: "Continue on iPad ·
 * Ch. 48". `position` is the progress through the chapter in thousandths (`row.position`, rounded by the caller's
 * query as `progress * 1000`), [PositionHint.episodeNumber] the chapter number (null when unknown), shown as
 * "Ch. 48", else the chapter's name.
 */
fun novelPositionHint(row: PositionRow?, ownInstallId: String): PositionHint? {
    row ?: return null
    val device = otherDevice(row, ownInstallId) ?: return null
    if (row.finished) return null
    val name = displayName(device)
    val number = row.number?.takeIf { it >= 0 }
    val chapter = when {
        number == null -> row.name
        number % 1.0 == 0.0 -> "Ch. ${number.toLong()}"
        else -> "Ch. $number"
    }
    return PositionHint(
        row.id,
        row.name,
        number,
        "Continue on $name · $chapter",
        row.position,
        device.id,
        name,
        row.stampMs,
    )
}

/** "12:31", "1:02:05" (`WatchContinueHint.clock`). */
fun watchClock(ms: Long): String {
    val total = maxOf(ms / 1000, 0)
    val hours = total / 3600
    val minutes = total % 3600 / 60
    val seconds = total % 60
    return if (hours > 0) {
        String.format(Locale.ROOT, "%d:%02d:%02d", hours, minutes, seconds)
    } else {
        String.format(Locale.ROOT, "%d:%02d", minutes, seconds)
    }
}

/** Set only when the recorded entry is for that same change (a newer local change has no row), not this install. */
private fun otherDevice(row: PositionRow, ownInstallId: String): SyncPositionDevice? {
    val entry = row.deviceId?.let { PositionEntry.fromRow(it, row.deviceName.orEmpty(), row.deviceAt ?: 0) }
    return positionDevice(entry, row.stampMs, null)?.takeIf { it.id != ownInstallId }
}

private fun displayName(device: SyncPositionDevice) = device.name.ifEmpty { "another device" }
