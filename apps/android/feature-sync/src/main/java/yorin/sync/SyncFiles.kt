package yorin.sync

import kotlinx.serialization.json.JsonElement
import java.io.ByteArrayOutputStream
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

/*
 * The files themselves: devices/<installID>.json (iOS SyncFile.swift) and media/<installID>.json.gz
 * (MediaSyncFile.swift), with their versioning: `fv` is the format that wrote the file, `mr` the oldest reader
 * that understands it; a reader older than `mr` skips the file and says so. Port of
 * apps/desktop/crates/yorin-sync/src/file.rs.
 */

/** One app install taking part in sync (`SyncDevice`; every key written and required). */
data class SyncDevice(
    val installId: String,
    val name: String,
    /** "Yorin", "Shiori", "Tachiyomi". */
    val brand: String,
    /** "iPhone", "Pixel 8". */
    val model: String,
    val appVersion: String,
) {
    internal fun toJ(): J = obj {
        put("id", J.Str(installId))
        put("n", J.Str(name))
        put("b", J.Str(brand))
        put("m", J.Str(model))
        put("v", J.Str(appVersion))
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncDevice {
            val o = asObj(value, "device")
            return SyncDevice(
                string(req(o, "id"), "id"),
                string(req(o, "n"), "n"),
                string(req(o, "b"), "b"),
                string(req(o, "m"), "m"),
                string(req(o, "v"), "v"),
            )
        }
    }
}

/** Why a file could not be taken in. */
sealed class FileError(message: String) : Exception(message) {
    /** `SyncFileError.newerFormat`, with iOS's message. */
    data class NewerFormat(val device: String, val format: Long) :
        FileError("$device uses a newer sync format. Update the app on this device to sync with it.")

    data class Invalid(val reason: String) : FileError("the file isn't a readable sync file ($reason)")
}

/** `Shiori Sync/devices/<installID>.json`: one device's snapshot and who wrote it. */
data class SyncFile(
    val format: Long,
    val minReader: Long,
    val device: SyncDevice,
    /** When the file was written, in milliseconds. */
    val writtenAt: Millis,
    val snapshot: SyncSnapshot,
    /** Settings and custom covers; files from older builds (and Android) have none. */
    val extras: SyncExtras?,
) {
    /** Plain JSON, sorted keys, slashes unescaped (`SyncFile.encoded`). */
    fun encoded(): ByteArray {
        val o = obj {
            put("fv", J.Int(format))
            put("mr", J.Int(minReader))
            put("d", device.toJ())
            put("at", J.Int(writtenAt))
            put("s", snapshot.toJ())
            putOpt("x", extras?.toJ())
        }
        return encodeJson(o, escapeSlashes = false).toByteArray(Charsets.UTF_8)
    }

    companion object {
        /** 2 added extras and category sorts; 3 added the device behind each reading position (`pd`). */
        const val FORMAT_VERSION = 3L
        const val MIN_READER_VERSION = 1L

        fun create(device: SyncDevice, writtenAt: Millis, snapshot: SyncSnapshot, extras: SyncExtras? = null) =
            SyncFile(
                FORMAT_VERSION,
                MIN_READER_VERSION,
                device,
                writtenAt,
                snapshot,
                extras?.takeIf { !it.isEmpty() },
            )

        /** Reads a file, plain or gzipped JSON. A file whose `mr` is newer than this reader is refused. */
        @Throws(FileError::class)
        fun decode(data: ByteArray): SyncFile {
            val value = parse(data)
            val (format, device) = checkHeader(value, FORMAT_VERSION)
            return invalidAsError {
                val o = asObj(value, "file")
                SyncFile(
                    format,
                    int(req(o, "mr"), "mr"),
                    device,
                    int(req(o, "at"), "at"),
                    SyncSnapshot.fromJ(req(o, "s")),
                    opt(o, "x")?.let(SyncExtras::fromJ),
                )
            }
        }
    }
}

/** `Shiori Sync/media/<installID>.json.gz`: one device's media snapshot, gzipped JSON. */
data class MediaSyncFile(
    val format: Long,
    val minReader: Long,
    val device: SyncDevice,
    val writtenAt: Millis,
    val snapshot: MediaSyncSnapshot,
) {
    /** The JSON before compression. */
    fun json(): ByteArray {
        val o = obj {
            put("fv", J.Int(format))
            put("mr", J.Int(minReader))
            put("d", device.toJ())
            put("at", J.Int(writtenAt))
            put("s", snapshot.toJ())
        }
        return encodeJson(o, escapeSlashes = false).toByteArray(Charsets.UTF_8)
    }

    /** Gzipped JSON (`MediaSyncFile.encoded`). */
    fun encoded(): ByteArray {
        val out = ByteArrayOutputStream()
        GZIPOutputStream(out).use { it.write(json()) }
        return out.toByteArray()
    }

    companion object {
        const val FORMAT_VERSION = 1L
        const val MIN_READER_VERSION = 1L

        fun create(device: SyncDevice, writtenAt: Millis, snapshot: MediaSyncSnapshot) =
            MediaSyncFile(FORMAT_VERSION, MIN_READER_VERSION, device, writtenAt, snapshot)

        /** Reads a file, gzipped or plain JSON. */
        @Throws(FileError::class)
        fun decode(data: ByteArray): MediaSyncFile {
            val value = parse(data)
            val (format, device) = checkHeader(value, FORMAT_VERSION)
            return invalidAsError {
                val o = asObj(value, "file")
                MediaSyncFile(
                    format,
                    int(req(o, "mr"), "mr"),
                    device,
                    int(req(o, "at"), "at"),
                    MediaSyncSnapshot.fromJ(req(o, "s")),
                )
            }
        }
    }
}

/** `Shiori Sync/novels/<installID>.json.gz`: one device's novels snapshot, gzipped JSON. */
data class NovelSyncFile(
    val format: Long,
    val minReader: Long,
    val device: SyncDevice,
    val writtenAt: Millis,
    val snapshot: NovelSyncSnapshot,
) {
    /** The JSON before compression. */
    fun json(): ByteArray {
        val o = obj {
            put("fv", J.Int(format))
            put("mr", J.Int(minReader))
            put("d", device.toJ())
            put("at", J.Int(writtenAt))
            put("s", snapshot.toJ())
        }
        return encodeJson(o, escapeSlashes = false).toByteArray(Charsets.UTF_8)
    }

    /** Gzipped JSON. */
    fun encoded(): ByteArray {
        val out = ByteArrayOutputStream()
        GZIPOutputStream(out).use { it.write(json()) }
        return out.toByteArray()
    }

    companion object {
        const val FORMAT_VERSION = 1L
        const val MIN_READER_VERSION = 1L

        fun create(device: SyncDevice, writtenAt: Millis, snapshot: NovelSyncSnapshot) =
            NovelSyncFile(FORMAT_VERSION, MIN_READER_VERSION, device, writtenAt, snapshot)

        /** Reads a file, gzipped or plain JSON. */
        @Throws(FileError::class)
        fun decode(data: ByteArray): NovelSyncFile {
            val value = parse(data)
            val (format, device) = checkHeader(value, FORMAT_VERSION)
            return invalidAsError {
                val o = asObj(value, "file")
                NovelSyncFile(
                    format,
                    int(req(o, "mr"), "mr"),
                    device,
                    int(req(o, "at"), "at"),
                    NovelSyncSnapshot.fromJ(req(o, "s")),
                )
            }
        }
    }
}

/** `Gzip.isGzip`: more than two bytes starting 1F 8B. */
internal fun isGzip(data: ByteArray): Boolean =
    data.size > 2 && data[0] == 0x1F.toByte() && data[1] == 0x8B.toByte()

private inline fun <T> invalidAsError(block: () -> T): T = try {
    block()
} catch (e: DecodeException) {
    throw FileError.Invalid(e.message.orEmpty())
}

private fun parse(data: ByteArray): JsonElement {
    val json = if (isGzip(data)) {
        try {
            GZIPInputStream(data.inputStream()).use { it.readBytes() }
        } catch (e: java.io.IOException) {
            throw FileError.Invalid("gzip: ${e.message}")
        }
    } else {
        data
    }
    return try {
        parseJson(json)
    } catch (e: IllegalArgumentException) {
        throw FileError.Invalid(e.message.orEmpty())
    }
}

/** Just enough of a file to tell whether the rest can be read (`SyncFileHeader`). */
private fun checkHeader(value: JsonElement, reader: Long): Pair<Long, SyncDevice> {
    val (format, minReader, device) = invalidAsError {
        val o = asObj(value, "file")
        Triple(int(req(o, "fv"), "fv"), int(req(o, "mr"), "mr"), SyncDevice.fromJ(req(o, "d")))
    }
    if (minReader > reader) throw FileError.NewerFormat(device.name, format)
    return format to device
}
