package app.yorin.yorin_extensions.host

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.Response
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/**
 * Page and cover images downloaded through a source's client, kept as files in [dir] so the Flutter side reads them
 * from disk instead of receiving megabytes through the channel. One file per source and address, written under a
 * temporary name first so parallel downloads of the same image never share a half-written file; [trim] keeps the
 * folder under a size.
 */
class ImageFiles(private val dir: File) {

    class ImageFile(val imageUrl: String, val contentType: String?, val file: File) {
        fun json(): JsonObject = buildJsonObject {
            put("imageUrl", imageUrl)
            put("contentType", contentType)
            put("path", file.absolutePath)
        }
    }

    fun cached(sourceId: Long, url: String): ImageFile? {
        val key = key(sourceId, url)
        for (extension in EXTENSIONS) {
            val file = File(dir, "$key.$extension")
            if (file.length() > 0) {
                file.setLastModified(System.currentTimeMillis())
                return ImageFile(url, CONTENT_TYPES.entries.firstOrNull { it.value == extension }?.key, file)
            }
        }
        return null
    }

    fun save(sourceId: Long, url: String, response: Response): ImageFile {
        if (!response.isSuccessful) {
            HostFailures.record(HostFailure.of(response))
            throw eu.kanade.tachiyomi.network.HttpException(response.code)
        }
        val contentType = response.header("Content-Type")?.substringBefore(';')?.trim()
        val target = File(dir, "${key(sourceId, url)}.${CONTENT_TYPES[contentType] ?: "img"}")
        dir.mkdirs()
        val part = File.createTempFile(target.name, PART, dir)
        try {
            response.body.byteStream().use { input -> part.outputStream().use { input.copyTo(it) } }
            if (!part.renameTo(target)) throw IOException("cannot keep ${target.name}")
        } finally {
            part.delete()
        }
        return ImageFile(url, contentType, target)
    }

    /** Removes the least recently used images (and stray partial files) until the folder holds at most [maxBytes]. */
    fun trim(maxBytes: Long) {
        val files = dir.listFiles()?.filter { it.isFile }.orEmpty()
        files.filter { it.name.endsWith(PART) }.forEach { it.delete() }
        var total = files.filterNot { it.name.endsWith(PART) }.sumOf { it.length() }
        for (file in files.filterNot { it.name.endsWith(PART) }.sortedBy { it.lastModified() }) {
            if (total <= maxBytes) break
            val size = file.length()
            if (file.delete()) total -= size
        }
    }

    private fun key(sourceId: Long, url: String): String =
        MessageDigest.getInstance("SHA-256").digest("$sourceId\n$url".toByteArray())
            .joinToString("") { "%02x".format(it) }
            .take(40)

    private companion object {
        const val PART = ".part"

        val CONTENT_TYPES = mapOf(
            "image/jpeg" to "jpg",
            "image/png" to "png",
            "image/webp" to "webp",
            "image/gif" to "gif",
            "image/avif" to "avif",
            "image/bmp" to "bmp",
        )

        val EXTENSIONS = CONTENT_TYPES.values + "img"
    }
}
