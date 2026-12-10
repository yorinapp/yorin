package yorin.sync

import java.io.File
import java.io.IOException

/** The picked folder can no longer be read or written: the grant was revoked, or the folder was deleted. */
class FolderAccessLostException(message: String, cause: Throwable? = null) : IOException(message, cause)

/** A file in a [SyncDir] directory. */
data class SyncDirEntry(val name: String, val lastModified: Millis?)

/**
 * The folder the user picked, as the sync engine sees it. A directory is a relative path with `/` separators
 * (`Shiori Sync/devices`); a missing one lists as empty. Names are plain file names.
 */
interface SyncDir {
    /** The files (not folders) directly in [dir], dot files and placeholders included. */
    @Throws(IOException::class)
    fun list(dir: String): List<SyncDirEntry>

    @Throws(IOException::class)
    fun read(dir: String, name: String): ByteArray

    /** Creates [dir] as needed and replaces [name] in one step, so a reader never sees half a file. */
    @Throws(IOException::class)
    fun writeAtomic(dir: String, name: String, data: ByteArray)

    /** Whether a file was there. */
    @Throws(IOException::class)
    fun delete(dir: String, name: String): Boolean

    @Throws(IOException::class)
    fun mkdirs(dir: String)

    fun lastModified(dir: String, name: String): Millis?
}

/** A [SyncDir] on a `java.io.File` folder (tests, desktop-style use). */
class FileSyncDir(private val root: File) : SyncDir {
    private fun dirFile(dir: String) = dir.split('/').filter { it.isNotEmpty() }.fold(root) { f, part -> File(f, part) }

    override fun list(dir: String): List<SyncDirEntry> =
        dirFile(dir).listFiles()?.filter { it.isFile }?.map { SyncDirEntry(it.name, it.lastModified()) }.orEmpty()

    override fun read(dir: String, name: String): ByteArray = File(dirFile(dir), name).readBytes()

    override fun writeAtomic(dir: String, name: String, data: ByteArray) {
        val directory = dirFile(dir)
        mkdirs(dir)
        // A hidden temporary file in the same directory (listings skip dot files), then a rename.
        val temporary = File(directory, ".$name.${System.nanoTime()}.tmp")
        temporary.writeBytes(data)
        try {
            java.nio.file.Files.move(
                temporary.toPath(),
                File(directory, name).toPath(),
                java.nio.file.StandardCopyOption.REPLACE_EXISTING,
            )
        } catch (e: IOException) {
            temporary.delete()
            throw e
        }
    }

    override fun delete(dir: String, name: String): Boolean = File(dirFile(dir), name).delete()

    override fun mkdirs(dir: String) {
        val directory = dirFile(dir)
        if (!directory.isDirectory && !directory.mkdirs()) throw IOException("cannot create $directory")
    }

    override fun lastModified(dir: String, name: String): Millis? =
        File(dirFile(dir), name).takeIf { it.isFile }?.lastModified()
}
