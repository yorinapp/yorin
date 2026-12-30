package app.yorin.flutter

import android.app.Activity
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.io.IOException
import java.lang.ref.WeakReference
import kotlin.concurrent.thread

/**
 * The Android side of folder sync (`app.yorin/sync_folder`, Dart `SafSyncStorage`): the folder is an
 * `ACTION_OPEN_DOCUMENT_TREE` grant, the same `content://` tree the native app kept in `folder_sync_tree_uri`, so
 * after an in-place update the picked folder is still readable with no new pick (the grant belongs to the app's
 * uid). Files live in `<tree>/Shiori Sync/<dir>/<name>` as the native `SafSyncDir` has them.
 *
 * Calls: `pick` -> `{uri, name}` or null (takes the persistable read/write grant), `list {tree, dir}` -> names,
 * `read {tree, dir, name}` -> bytes or null, `write {tree, dir, name, bytes}`, `remove {tree, dir, name}`,
 * `exists {tree, dir, name}`, `check {tree}` -> whether the tree can still be listed.
 */
object SyncFolderChannel {
    private const val REQUEST = 7311
    private const val ROOT = "Shiori Sync"
    private var host: WeakReference<Activity>? = null
    private var pending: MethodChannel.Result? = null

    fun attach(activity: Activity, channel: MethodChannel) {
        host = WeakReference(activity)
        channel.setMethodCallHandler { call, result ->
            if (call.method == "pick") {
                pick(activity, result)
                return@setMethodCallHandler
            }
            val tree = call.argument<String>("tree")
            if (tree == null) {
                result.error("failed", "No folder.", null)
                return@setMethodCallHandler
            }
            // Off the main thread: a provider (Drive, a NAS) can take seconds.
            thread(name = "sync-folder") {
                val outcome = runCatching { run(activity.applicationContext, Uri.parse(tree), call.method, call) }
                activity.runOnUiThread {
                    outcome.fold(
                        { result.success(it) },
                        { result.error(if (it is SecurityException) "lost" else "failed", it.message, null) },
                    )
                }
            }
        }
    }

    private fun pick(activity: Activity, result: MethodChannel.Result) {
        pending?.success(null)
        pending = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
        )
        try {
            activity.startActivityForResult(intent, REQUEST)
        } catch (e: Exception) {
            pending = null
            result.error("failed", "No file picker is available.", null)
        }
    }

    /** From `MainActivity.onActivityResult`. Returns whether the request was this one's. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST) return false
        val result = pending ?: return true
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        val activity = host?.get()
        try {
            activity?.contentResolver?.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (e: SecurityException) {
            result.error("failed", "The folder cannot be kept.", null)
            return true
        }
        val name = runCatching {
            val id = DocumentsContract.getTreeDocumentId(uri)
            id.substringAfterLast(':').substringAfterLast('/').ifEmpty { id }
        }.getOrDefault("")
        result.success(mapOf("uri" to uri.toString(), "name" to name))
        return true
    }

    private fun run(context: Context, tree: Uri, method: String, call: io.flutter.plugin.common.MethodCall): Any? {
        val dir = SafDir(context.contentResolver, tree)
        val directory = call.argument<String>("dir") ?: ""
        val name = call.argument<String>("name") ?: ""
        return when (method) {
            "list" -> dir.list(directory)
            "read" -> dir.read(directory, name)
            "write" -> {
                dir.write(directory, name, call.argument<ByteArray>("bytes") ?: ByteArray(0))
                null
            }
            "remove" -> {
                dir.delete(directory, name)
                null
            }
            "exists" -> dir.exists(directory, name)
            "check" -> {
                dir.check()
                true
            }
            else -> throw IOException("unknown call $method")
        }
    }

    /** `<tree>/Shiori Sync/<dir>/<name>` over [DocumentsContract], one query per folder per call. */
    private class SafDir(private val resolver: ContentResolver, private val tree: Uri) {
        private class Child(val id: String, val isDirectory: Boolean)

        private val rootId = DocumentsContract.getTreeDocumentId(tree)
        private val cache = HashMap<String, Map<String, Child>>()

        private fun uri(id: String): Uri = DocumentsContract.buildDocumentUriUsingTree(tree, id)

        private fun children(id: String): Map<String, Child> = cache.getOrPut(id) {
            val map = LinkedHashMap<String, Child>()
            val cursor = resolver.query(
                DocumentsContract.buildChildDocumentsUriUsingTree(tree, id),
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                ),
                null,
                null,
                null,
            ) ?: throw IOException("The folder cannot be read")
            cursor.use {
                while (it.moveToNext()) {
                    map[it.getString(1)] = Child(it.getString(0), it.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR)
                }
            }
            map
        }

        fun check() {
            children(rootId)
        }

        /** The id of `Shiori Sync/<dir>`, created when [create]. */
        private fun folder(dir: String, create: Boolean): String? {
            var id = rootId
            for (part in listOf(ROOT) + dir.split('/').filter { it.isNotEmpty() }) {
                val existing = children(id)[part]
                id = when {
                    existing != null && existing.isDirectory -> existing.id
                    existing != null -> throw IOException("$part is a file, not a folder")
                    create -> {
                        val made = DocumentsContract.createDocument(
                            resolver,
                            uri(id),
                            DocumentsContract.Document.MIME_TYPE_DIR,
                            part,
                        ) ?: throw IOException("cannot create $part")
                        cache.remove(id)
                        DocumentsContract.getDocumentId(made)
                    }
                    else -> return null
                }
            }
            return id
        }

        fun list(dir: String): List<String> {
            val id = folder(dir, create = false) ?: return emptyList()
            return children(id).filterValues { !it.isDirectory }.keys.toList()
        }

        fun exists(dir: String, name: String): Boolean {
            val id = folder(dir, create = false) ?: return false
            return children(id)[name]?.isDirectory == false
        }

        fun read(dir: String, name: String): ByteArray? {
            val id = folder(dir, create = false) ?: return null
            val child = children(id)[name]?.takeUnless { it.isDirectory } ?: return null
            return resolver.openInputStream(uri(child.id))?.use { it.readBytes() }
                ?: throw FileNotFoundException("$dir/$name")
        }

        /**
         * Through a temporary file, as the native `SafSyncDir`: a provider cannot rename over an existing file, so the
         * target is renamed to only when absent, and otherwise written in place with the temporary copy kept until the
         * new content is there.
         */
        fun write(dir: String, name: String, data: ByteArray) {
            val id = folder(dir, create = true) ?: throw IOException("cannot create $dir")
            val temporary = ".$name.${System.nanoTime()}.tmp"
            val temp = DocumentsContract.createDocument(resolver, uri(id), "application/octet-stream", temporary)
                ?: throw IOException("cannot create $dir/$temporary")
            cache.remove(id)
            try {
                resolver.openOutputStream(temp, "wt")?.use { it.write(data) } ?: throw IOException("cannot write $dir/$name")
            } catch (e: IOException) {
                runCatching { DocumentsContract.deleteDocument(resolver, temp) }
                throw e
            }
            if (children(id)[name] == null) {
                val renamed = runCatching { DocumentsContract.renameDocument(resolver, temp, name) }.getOrNull()
                cache.remove(id)
                if (renamed != null && children(id)[name] != null) return
            }
            val target = children(id)[name]?.id?.let { uri(it) }
                ?: DocumentsContract.createDocument(resolver, uri(id), "application/octet-stream", name)
                ?: throw IOException("cannot create $dir/$name")
            resolver.openOutputStream(target, "wt")?.use { it.write(data) } ?: throw IOException("cannot write $dir/$name")
            runCatching { DocumentsContract.deleteDocument(resolver, temp) }
            cache.remove(id)
        }

        fun delete(dir: String, name: String) {
            val id = folder(dir, create = false) ?: return
            val child = children(id)[name] ?: return
            DocumentsContract.deleteDocument(resolver, uri(child.id))
            cache.remove(id)
        }
    }
}
