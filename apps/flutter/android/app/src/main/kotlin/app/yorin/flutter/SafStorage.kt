package app.yorin.flutter

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import androidx.documentfile.provider.DocumentFile
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * The native Android app kept chapter downloads, the local source and automatic backups in the folder the user picked
 * (`StoragePreferences.baseStorageDirectory`, a `content://` tree URI as a rule, a path on older installs), under
 * `downloads/`, `local/` and `autobackup/` (`StorageManager`). Dart reads files with `dart:io`, so this channel
 * (`app.yorin/saf_storage`, Dart `SafMigration`) copies those folders, with the same layout, into the app's own storage
 * once. Nothing in the picked folder is changed or deleted by that copy: the persisted grant survives the in-place update.
 * `exportFile` and `pruneBackups` are the only calls that write to the folder: automatic backups copied to
 * `autobackup/` (Settings > Data and storage), never the downloads.
 */
object SafStorage {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun attach(context: Context, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            val tree = call.argument<String>("tree")
            val child = call.argument<String>("child")
            fun reply(block: () -> Any?) {
                io.execute {
                    val value = try {
                        block()
                    } catch (error: Throwable) {
                        main.post { result.error("saf", error.message, null) }
                        return@execute
                    }
                    main.post { result.success(value) }
                }
            }
            when (call.method) {
                // Whether the folder (and `child` under it) is reachable and its size in bytes.
                "measure" -> reply {
                    val dir = child(context, tree, child)
                    if (dir == null) mapOf("exists" to false, "bytes" to 0L, "files" to 0) else {
                        val totals = longArrayOf(0, 0)
                        measure(dir, totals)
                        mapOf("exists" to true, "bytes" to totals[0], "files" to totals[1].toInt())
                    }
                }
                // Copies `child` into the directory `dest`; files already there with the same size are kept, so a
                // run that was interrupted continues. Returns the numbers copied and failed.
                "copy" -> reply {
                    val dir = child(context, tree, child) ?: return@reply mapOf("copied" to 0, "failed" to 0, "skipped" to 0)
                    val dest = File(call.argument<String>("dest") ?: return@reply null)
                    val counts = IntArray(3)
                    copy(context, dir, dest, counts)
                    mapOf("copied" to counts[0], "failed" to counts[1], "skipped" to counts[2])
                }
                // Puts the file at `src` into `child` of the tree as `name`, replacing a file of that name; the copy is
                // checked against the source's size before the old one goes. True when it arrived.
                "exportFile" -> reply {
                    val base = root(context, tree) ?: return@reply false
                    val src = File(call.argument<String>("src") ?: return@reply false)
                    val name = call.argument<String>("name") ?: return@reply false
                    if (!src.isFile) return@reply false
                    val dir: DocumentFile = if (child.isNullOrEmpty()) {
                        base
                    } else {
                        base.findFile(child)?.takeIf { it.isDirectory } ?: base.createDirectory(child)
                            ?: return@reply false
                    }
                    val partName = "$name.yorin-part"
                    dir.findFile(partName)?.delete()
                    val part = dir.createFile("application/octet-stream", partName) ?: return@reply false
                    try {
                        context.contentResolver.openOutputStream(part.uri, "w")?.use { output ->
                            src.inputStream().use { it.copyTo(output) }
                        } ?: throw IllegalStateException("no stream")
                        if (part.length() != src.length()) throw IllegalStateException("short copy")
                        dir.findFile(name)?.delete()
                        if (!part.renameTo(name)) throw IllegalStateException("rename")
                        true
                    } catch (error: Exception) {
                        part.delete()
                        false
                    }
                }
                // Deletes the backups of ours (`tachiyomi_*.tachibk`) in `child` beyond the newest `keep`.
                "pruneBackups" -> reply {
                    val dir = child(context, tree, child) ?: return@reply 0
                    val keep = call.argument<Int>("keep") ?: return@reply 0
                    val ours = dir.listFiles()
                        .filter { it.isFile && (it.name ?: "").let { n -> n.startsWith("tachiyomi_") && n.endsWith(".tachibk") } }
                        .sortedByDescending { it.name }
                    var removed = 0
                    for (old in ours.drop(keep)) if (old.delete()) removed++
                    removed
                }
                "freeBytes" -> reply {
                    val dest = File(call.argument<String>("dest") ?: return@reply null)
                    dest.mkdirs()
                    StatFs(dest.absolutePath).availableBytes
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun root(context: Context, tree: String?): DocumentFile? {
        if (tree.isNullOrEmpty()) return null
        val uri = Uri.parse(tree)
        val document = if (uri.scheme == "content") {
            DocumentFile.fromTreeUri(context, uri)
        } else {
            val file = File(if (uri.scheme == "file") uri.path ?: return null else tree)
            if (file.isDirectory) DocumentFile.fromFile(file) else null
        }
        return document?.takeIf { it.exists() && it.isDirectory }
    }

    private fun child(context: Context, tree: String?, name: String?): DocumentFile? {
        val base = root(context, tree) ?: return null
        if (name.isNullOrEmpty()) return base
        return base.findFile(name)?.takeIf { it.isDirectory }
    }

    private fun measure(dir: DocumentFile, totals: LongArray) {
        for (entry in dir.listFiles()) {
            if (entry.isDirectory) measure(entry, totals) else {
                totals[0] += entry.length()
                totals[1] += 1
            }
        }
    }

    private fun copy(context: Context, dir: DocumentFile, dest: File, counts: IntArray) {
        dest.mkdirs()
        for (entry in dir.listFiles()) {
            val name = entry.name ?: continue
            val target = File(dest, name)
            if (entry.isDirectory) {
                copy(context, entry, target, counts)
                continue
            }
            if (target.isFile && target.length() == entry.length()) {
                counts[2]++
                continue
            }
            // Copy to a temporary name and rename, so a half-copied file never looks complete.
            val part = File(dest, "$name.yorin-part")
            try {
                context.contentResolver.openInputStream(entry.uri)?.use { input ->
                    part.outputStream().use { output -> input.copyTo(output) }
                } ?: throw IllegalStateException("no stream")
                if (part.length() != entry.length() && entry.length() > 0) throw IllegalStateException("short copy")
                if (target.exists()) target.delete()
                if (!part.renameTo(target)) throw IllegalStateException("rename")
                counts[0]++
            } catch (error: Exception) {
                part.delete()
                counts[1]++
            }
        }
    }
}
