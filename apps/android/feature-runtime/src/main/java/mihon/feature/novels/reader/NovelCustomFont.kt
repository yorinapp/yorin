package mihon.feature.novels.reader

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import mihon.core.common.extensions.readAtMost
import java.io.File

/**
 * The reader's one imported font (TTF, OTF, WOFF or WOFF2), kept in the app's files and served to the web view at
 * `/custom-font/<file>`. Its family name goes in `customFontName`; the file is not in backups.
 */
class NovelCustomFont(context: Context) {
    private val appContext = context.applicationContext
    private val dir get() = File(appContext.filesDir, "novel-custom-font")

    /** The file name the web view asks for, or null when no font was imported. */
    val fileName: String? get() = dir.listFiles()?.firstOrNull { it.isFile }?.name

    val file: File? get() = fileName?.let { File(dir, it) }

    /** Copies [uri] in (replacing the old font) and returns the family name to store; null when it is no font. */
    fun import(uri: Uri): String? {
        val resolver = appContext.contentResolver
        val head = resolver.openInputStream(uri)?.use { it.readAtMost(4) } ?: return null
        val extension = extensionOf(head) ?: return null
        val size = resolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0)) it.getLong(0) else null
        }
        if (size != null && size > MAX_BYTES) return null
        val label = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }
        dir.deleteRecursively()
        dir.mkdirs()
        val target = File(dir, "font.$extension")
        resolver.openInputStream(uri)?.use { input ->
            target.outputStream().use { out ->
                var total = 0L
                val buffer = ByteArray(BUFFER)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    total += read
                    if (total > MAX_BYTES) {
                        dir.deleteRecursively()
                        return null
                    }
                    out.write(buffer, 0, read)
                }
            }
        } ?: return null
        return familyName(label)
    }

    fun remove() {
        dir.deleteRecursively()
    }

    companion object {
        const val MAX_BYTES = 25L * 1024 * 1024
        private const val BUFFER = 64 * 1024

        /** The extension for a font whose first bytes are [head], by its signature; null for anything else. */
        fun extensionOf(head: ByteArray): String? {
            if (head.size < 4) return null
            val tag = String(head, 0, 4, Charsets.ISO_8859_1)
            return when {
                tag == "OTTO" -> "otf"
                tag == "wOFF" -> "woff"
                tag == "wOF2" -> "woff2"
                tag == "true" || tag == "ttcf" -> "ttf"
                head.contentEquals(byteArrayOf(0, 1, 0, 0)) -> "ttf"
                else -> null
            }
        }

        /** A CSS-safe family name from the file's display name. */
        fun familyName(displayName: String?): String {
            val base = displayName.orEmpty().substringBeforeLast('.')
                .replace(Regex("[\\u0000-\\u001f\\u007f\"'\\\\;{}<>]"), "").trim().take(MAX_NAME)
            return base.ifEmpty { "Custom font" }
        }

        private const val MAX_NAME = 100
    }
}
