package app.yorin.flutter

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.cache.ContentMetadata
import androidx.media3.datasource.cache.NoOpCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.offline.DefaultDownloadIndex
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * The native Android app's downloaded episodes, read for the one-time conversion (Dart `LegacyMediaDownloadExporter`,
 * `lib/data/importer/legacy_media_downloads.dart`). The old app kept them in a Media3 [SimpleCache] under
 * `<external files>/media-downloads/cache` and listed them in the download index of `databases/exoplayer_internal.db`
 * (`MediaDownloads.kt`); every cached file has the key `<download id>|<url>`. This opens both exactly as the old app
 * did (same database provider, same folder) and only reads, except [remove], which Dart calls once its own copy is
 * saved and checked.
 *
 * Calls arrive on the channel `app.yorin/legacy_import`: `mediaDownloadsList`, `mediaDownloadsExport`,
 * `mediaDownloadsRemove`, `freeBytes`. All of them run on one background thread.
 */
@OptIn(UnstableApi::class)
class LegacyMediaDownloads(private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val root: File get() = File(context.getExternalFilesDir(null) ?: context.filesDir, "media-downloads")

    private var database: StandaloneDatabaseProvider? = null
    private var cache: SimpleCache? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        executor.execute {
            val outcome = try {
                Result.success(
                    when (call.method) {
                        "mediaDownloadsList" -> list()
                        "mediaDownloadsExport" -> export(call.argument<String>("id")!!, File(call.argument<String>("outDir")!!))
                        "mediaDownloadsRemove" -> remove(call.argument<String>("id")!!)
                        "freeBytes" -> StatFs(call.argument<String>("path")!!).availableBytes
                        else -> null
                    },
                )
            } catch (error: Throwable) {
                Result.failure(error)
            }
            main.post {
                outcome.fold(
                    { value -> if (call.method.startsWith("mediaDownloads") || call.method == "freeBytes") result.success(value) else result.notImplemented() },
                    { error -> result.error("legacy_media_downloads", error.message, null) },
                )
            }
        }
    }

    /** True when the old app left an index to read (no index, no downloads: nothing is created for a new install). */
    private fun hasIndex(): Boolean = context.getDatabasePath(DATABASE_NAME).exists()

    private fun database(): StandaloneDatabaseProvider = database ?: StandaloneDatabaseProvider(context).also { database = it }

    private fun cache(): SimpleCache =
        cache ?: SimpleCache(File(root, "cache"), NoOpCacheEvictor(), database()).also { cache = it }

    /** Every download of the index: id, URL, state (Media3's `Download.STATE_*`), bytes and the request data as text. */
    private fun list(): List<Map<String, Any?>> {
        if (!hasIndex()) return emptyList()
        val rows = mutableListOf<Map<String, Any?>>()
        DefaultDownloadIndex(database()).getDownloads().use { cursor ->
            while (cursor.moveToNext()) {
                val download = cursor.download
                rows += mapOf(
                    "id" to download.request.id,
                    "uri" to download.request.uri.toString(),
                    "mimeType" to download.request.mimeType,
                    "state" to download.state,
                    "bytes" to maxOf(download.bytesDownloaded, download.contentLength.coerceAtLeast(0)),
                    "data" to download.request.data?.toString(Charsets.UTF_8),
                )
            }
        }
        return rows
    }

    /**
     * Writes each cached resource of download [id] to `<outDir>/<n>` by joining its spans in order, and reports for each
     * the URL, the file, the bytes written and whether they are the whole resource (the spans are contiguous from byte 0
     * and reach the content length the cache recorded). Nothing is read from the network.
     */
    private fun export(id: String, outDir: File): List<Map<String, Any?>> {
        outDir.mkdirs()
        val cache = cache()
        val prefix = "$id|"
        val rows = mutableListOf<Map<String, Any?>>()
        for ((n, key) in cache.keys.filter { it.startsWith(prefix) }.sorted().withIndex()) {
            val length = ContentMetadata.getContentLength(cache.getContentMetadata(key))
            val file = File(outDir, n.toString())
            var written = 0L
            var contiguous = true
            file.outputStream().buffered().use { out ->
                for (span in cache.getCachedSpans(key)) {
                    val source = span.file
                    if (!span.isCached || source == null) {
                        contiguous = false
                        break
                    }
                    if (span.position > written) {
                        contiguous = false
                        break
                    }
                    val skip = written - span.position
                    if (skip >= span.length) continue
                    source.inputStream().use { input ->
                        input.channel.position(skip)
                        val buffer = ByteArray(BUFFER)
                        var left = span.length - skip
                        while (left > 0) {
                            val read = input.read(buffer, 0, minOf(buffer.size.toLong(), left).toInt())
                            if (read < 0) break
                            out.write(buffer, 0, read)
                            left -= read
                            written += read
                        }
                        if (left > 0) contiguous = false
                    }
                    if (!contiguous) break
                }
            }
            rows += mapOf(
                "url" to key.removePrefix(prefix),
                "file" to file.absolutePath,
                "bytes" to written,
                "complete" to (contiguous && length != C.LENGTH_UNSET.toLong() && written == length),
            )
        }
        return rows
    }

    /** Deletes the old download: its cached resources and its index entry. */
    private fun remove(id: String): Any? {
        val cache = cache()
        val prefix = "$id|"
        for (key in cache.keys.filter { it.startsWith(prefix) }) cache.removeResource(key)
        DefaultDownloadIndex(database()).removeDownload(id)
        return null
    }

    private companion object {
        const val DATABASE_NAME = "exoplayer_internal.db"
        const val BUFFER = 64 * 1024
    }
}
