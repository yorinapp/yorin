package yorin.sync

import java.io.IOException

/*
 * The shared folder (iOS SyncFolder.swift): <picked folder>/Shiori Sync/{devices,covers,media}. Each device only
 * ever writes its own file, atomically. iCloud Drive keeps files not downloaded yet as `.<name>.icloud`
 * placeholders: they are counted as pending and read on a later sync. Port of
 * apps/desktop/crates/yorin-sync/src/folder.rs.
 */

/** The folder keeps the Shiori name after the Yorin rename, so existing installs keep finding each other. */
const val DIRECTORY_NAME = "Shiori Sync"
private const val FILE_EXTENSION = "json"
private const val MEDIA_FILE_EXTENSION = "json.gz"
private const val PLACEHOLDER_SUFFIX = ".icloud"

/** Whether [name] is an iCloud placeholder (`.<name>.icloud`) for a file not downloaded yet. */
fun isPlaceholder(name: String): Boolean =
    name.startsWith(".") && name.endsWith(PLACEHOLDER_SUFFIX) && name.length > PLACEHOLDER_SUFFIX.length

/** The real file name behind a placeholder (`.AAA.json.icloud` is `AAA.json`) when it has the extension. */
fun placeholderTarget(name: String, extension: String): String? {
    if (!isPlaceholder(name)) return null
    val target = name.substring(1, name.length - PLACEHOLDER_SUFFIX.length)
    return target.takeIf { it.endsWith(".$extension") }
}

/** The files in one of the folder's directories. */
internal class Listing(
    /** Files on this device, ready to read, sorted by name. */
    val ready: List<String>,
    /** Files still downloading (placeholders), by the real name. */
    val pending: List<String>,
)

/** `Shiori Sync` inside the folder the user picked. */
class SyncFolder(private val picked: SyncDir) {
    internal fun list(): Listing = list(DEVICES_DIR, FILE_EXTENSION)

    internal fun listMedia(): Listing = list(MEDIA_DIR, MEDIA_FILE_EXTENSION)

    internal fun read(name: String): ByteArray = picked.read(DEVICES_DIR, name)

    internal fun listNovels(): Listing = list(NOVELS_DIR, MEDIA_FILE_EXTENSION)

    internal fun readMedia(name: String): ByteArray = picked.read(MEDIA_DIR, name)

    internal fun readNovels(name: String): ByteArray = picked.read(NOVELS_DIR, name)

    internal fun writeNovels(data: ByteArray, installId: String) =
        picked.writeAtomic(NOVELS_DIR, novelFileName(installId), data)

    internal fun write(data: ByteArray, installId: String) =
        picked.writeAtomic(DEVICES_DIR, fileName(installId), data)

    internal fun writeMedia(data: ByteArray, installId: String) =
        picked.writeAtomic(MEDIA_DIR, mediaFileName(installId), data)

    private fun list(dir: String, extension: String): Listing {
        val suffix = ".$extension"
        val ready = ArrayList<String>()
        val pending = ArrayList<String>()
        for (entry in picked.list(dir)) {
            val name = entry.name
            val target = placeholderTarget(name, extension)
            if (target != null) {
                pending.add(target)
            } else if (name.endsWith(suffix) && !name.startsWith(".")) {
                ready.add(name)
            }
        }
        pending.removeAll(ready.toSet())
        ready.sortWith(utf8Order)
        return Listing(ready, pending)
    }

    companion object {
        const val DEVICES_DIR = "$DIRECTORY_NAME/devices"
        const val COVERS_DIR = "$DIRECTORY_NAME/covers"
        const val MEDIA_DIR = "$DIRECTORY_NAME/media"
        const val NOVELS_DIR = "$DIRECTORY_NAME/novels"

        fun fileName(installId: String) = "$installId.$FILE_EXTENSION"

        fun mediaFileName(installId: String) = "$installId.$MEDIA_FILE_EXTENSION"

        fun novelFileName(installId: String) = "$installId.$MEDIA_FILE_EXTENSION"
    }
}

/** UUID-like letters, digits and dashes only, so an id never names a path outside the folder. */
private fun isInstallId(id: String): Boolean =
    id.isNotEmpty() && id.length <= 64 && id.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' }

/**
 * "Forget this device": removes another device's files (`devices/<id>.json`, `media/<id>.json.gz`,
 * `novels/<id>.json.gz` and their iCloud placeholders) so it stops showing up and its state is no longer merged.
 * What it already contributed stays in this device's database and file. A device still in use writes its file
 * again on its next sync. This device's own files are never removed. Returns how many files went.
 */
@Throws(IOException::class)
fun forgetDevice(picked: SyncDir, installId: String, ownInstallId: String): Int {
    if (!isInstallId(installId) || installId.equals(ownInstallId, ignoreCase = true)) return 0
    var removed = 0
    for ((dir, name) in listOf(
        SyncFolder.DEVICES_DIR to SyncFolder.fileName(installId),
        SyncFolder.MEDIA_DIR to SyncFolder.mediaFileName(installId),
        SyncFolder.NOVELS_DIR to SyncFolder.novelFileName(installId),
    )) {
        for (candidate in listOf(name, ".$name$PLACEHOLDER_SUFFIX")) {
            if (picked.delete(dir, candidate)) removed++
        }
    }
    return removed
}
