package mihon.feature.foldersync

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import yorin.sync.FolderAccessLostException
import yorin.sync.Millis
import yorin.sync.SyncDir
import yorin.sync.SyncDirEntry
import java.io.FileNotFoundException
import java.io.IOException

/**
 * A [SyncDir] on a folder the user picked with `ACTION_OPEN_DOCUMENT_TREE`. Talks to the provider through
 * [DocumentsContract] directly: one query lists a whole folder with names and times, where `DocumentFile.findFile`
 * would query per lookup. Children are cached for the life of this object, so make one per run.
 */
class SafSyncDir(context: Context, private val tree: Uri) : SyncDir {

    private val resolver: ContentResolver = context.contentResolver

    private class Child(val documentId: String, val isDirectory: Boolean, val lastModified: Millis?)

    private class Folder(val documentId: String) {
        var children: MutableMap<String, Child>? = null
    }

    private val folders = HashMap<String, Folder>()
    private val rootId: String = DocumentsContract.getTreeDocumentId(tree)

    override fun list(dir: String): List<SyncDirEntry> {
        val folder = resolve(dir, create = false) ?: return emptyList()
        return children(folder).filterValues { !it.isDirectory }.map { (name, child) ->
            SyncDirEntry(name, child.lastModified)
        }
    }

    override fun read(dir: String, name: String): ByteArray {
        val folder = resolve(dir, create = false) ?: throw FileNotFoundException("$dir/$name")
        val child = children(folder)[name]?.takeUnless { it.isDirectory } ?: throw FileNotFoundException("$dir/$name")
        return guarded {
            resolver.openInputStream(documentUri(child.documentId))?.use { it.readBytes() }
                ?: throw IOException("cannot open $dir/$name")
        }
    }

    override fun writeAtomic(dir: String, name: String, data: ByteArray) {
        val folder = resolve(dir, create = true) ?: throw IOException("cannot create $dir")
        val kids = children(folder)
        // Left over from a run that was cut short.
        kids.keys.filter { it.startsWith(".$name.") && it.endsWith(TEMP_SUFFIX) }.forEach { deleteChild(folder, it) }
        val temporary = ".$name.${System.nanoTime()}$TEMP_SUFFIX"
        val tempId = createDocument(folder, temporary) ?: throw IOException("cannot create $dir/$temporary")
        try {
            guarded {
                resolver.openOutputStream(documentUri(tempId), "wt")?.use { it.write(data) }
                    ?: throw IOException("cannot write $dir/$temporary")
            }
        } catch (e: IOException) {
            runCatching { DocumentsContract.deleteDocument(resolver, documentUri(tempId)) }
            throw e
        }
        // A provider cannot rename over an existing file, so the target is never deleted first: it is renamed to only
        // when absent, and otherwise written in place, the temporary file staying until the new content is there.
        if (children(folder)[name] == null) {
            val renamed = runCatching {
                DocumentsContract.renameDocument(resolver, documentUri(tempId), name)
            }.getOrNull()
            folder.children = null
            if (renamed != null && children(folder)[name] != null) return
        }
        val target = children(folder)[name]?.documentId ?: createDocument(folder, name)
            ?: throw IOException("cannot create $dir/$name")
        guarded {
            resolver.openOutputStream(documentUri(target), "wt")?.use { it.write(data) }
                ?: throw IOException("cannot write $dir/$name")
        }
        // On a failed write the temporary file stays (the next run removes it) as the only whole copy.
        runCatching { DocumentsContract.deleteDocument(resolver, documentUri(tempId)) }
        folder.children = null
    }

    override fun delete(dir: String, name: String): Boolean {
        val folder = resolve(dir, create = false) ?: return false
        return deleteChild(folder, name)
    }

    override fun mkdirs(dir: String) {
        resolve(dir, create = true) ?: throw IOException("cannot create $dir")
    }

    override fun lastModified(dir: String, name: String): Millis? {
        val folder = resolve(dir, create = false) ?: return null
        return children(folder)[name]?.takeUnless { it.isDirectory }?.lastModified
    }

    /** Fails with [FolderAccessLostException] when the picked folder itself cannot be listed. */
    fun check() {
        children(root())
    }

    private fun root() = folders.getOrPut("") { Folder(rootId) }

    private fun resolve(dir: String, create: Boolean): Folder? {
        var path = ""
        var folder = root()
        for (part in dir.split('/').filter { it.isNotEmpty() }) {
            path = if (path.isEmpty()) part else "$path/$part"
            val known = folders[path]
            if (known != null) {
                folder = known
                continue
            }
            val existing = children(folder)[part]
            val next = when {
                existing != null && existing.isDirectory -> Folder(existing.documentId)
                existing != null -> throw IOException("$part is a file, not a folder")
                create -> {
                    val id = createDocument(folder, part, directory = true) ?: throw IOException("cannot create $path")
                    Folder(id)
                }
                else -> return null
            }
            folders[path] = next
            folder = next
        }
        return folder
    }

    private fun children(folder: Folder): MutableMap<String, Child> {
        folder.children?.let { return it }
        val map = LinkedHashMap<String, Child>()
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, folder.documentId)
        guarded {
            val cursor = resolver.query(
                uri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                ),
                null,
                null,
                null,
            ) ?: throw FolderAccessLostException("The folder cannot be read")
            cursor.use {
                while (it.moveToNext()) {
                    val modified = if (it.isNull(3)) null else it.getLong(3).takeIf { ms -> ms > 0 }
                    map[it.getString(1)] = Child(
                        documentId = it.getString(0),
                        isDirectory = it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR,
                        lastModified = modified,
                    )
                }
            }
        }
        folder.children = map
        return map
    }

    private fun createDocument(folder: Folder, name: String, directory: Boolean = false): String? {
        val parent = documentUri(folder.documentId)
        val mime = if (directory) DocumentsContract.Document.MIME_TYPE_DIR else "application/octet-stream"
        val created = guarded { DocumentsContract.createDocument(resolver, parent, mime, name) } ?: return null
        folder.children = null
        return DocumentsContract.getDocumentId(created)
    }

    private fun deleteChild(folder: Folder, name: String): Boolean {
        val child = children(folder)[name] ?: return false
        val gone = guarded { DocumentsContract.deleteDocument(resolver, documentUri(child.documentId)) }
        folder.children = null
        return gone
    }

    private fun documentUri(documentId: String): Uri = DocumentsContract.buildDocumentUriUsingTree(tree, documentId)

    /** A revoked grant or a deleted folder surfaces as one clear error. */
    private fun <T> guarded(block: () -> T): T = try {
        block()
    } catch (e: SecurityException) {
        throw FolderAccessLostException("Access to the folder was revoked", e)
    } catch (e: IllegalArgumentException) {
        throw FolderAccessLostException("The folder is no longer there", e)
    } catch (e: UnsupportedOperationException) {
        throw FolderAccessLostException("The folder is no longer there", e)
    }

    private companion object {
        const val TEMP_SUFFIX = ".tmp"
    }
}
