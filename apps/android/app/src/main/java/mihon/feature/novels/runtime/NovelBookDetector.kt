package mihon.feature.novels.runtime

import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CodingErrorAction
import java.util.zip.ZipFile

/**
 * What a downloaded file is, decided from its bytes (docs/NOVELS_PLAN.md, "Book files", "Formats"); the plugin's
 * `format` hint is never read. The reference is `shared/novel-runtime/harness/detect.mjs`, pinned by
 * `contracts/fixtures/novels/bookfiles/signature-cases.json`.
 */
object NovelBookDetector {

    sealed interface Result {
        data class Format(val format: String) : Result

        /** An HTML page where the book should be. */
        data object Html : Result

        /** A ZIP that is not a book. */
        data object Archive : Result

        /** Bytes that match no format. */
        data object Unknown : Result
    }

    /** Formats Yorin opens in its own readers; every other one goes to another app. */
    val READABLE = setOf("epub", "pdf")

    /** The MIME type for "Open in another app", from a detected format. */
    fun mimeType(format: String?): String = when (format) {
        "epub" -> "application/epub+zip"
        "pdf" -> "application/pdf"
        "mobi", "azw", "azw3" -> "application/x-mobipocket-ebook"
        "fb2" -> "application/x-fictionbook+xml"
        "fb2.zip", "cbz" -> "application/zip"
        "djvu" -> "image/vnd.djvu"
        "cbr" -> "application/vnd.rar"
        "txt" -> "text/plain"
        "rtf" -> "application/rtf"
        "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        else -> "*/*"
    }

    fun detect(file: File): Result = try {
        detectOrThrow(file)
    } catch (_: IOException) {
        Result.Unknown
    }

    private fun detectOrThrow(file: File): Result {
        val head = ByteArray(HEAD)
        val read = file.inputStream().use { it.readNBytes(head, 0, HEAD) }
        val bytes = head.copyOf(read)
        return when {
            isHtml(bytes) -> Result.Html
            ascii(bytes, 0, 1024).contains("%PDF-") -> Result.Format("pdf")
            startsWith(bytes, "BOOKMOBI", 60) -> Result.Format("mobi")
            startsWith(bytes, "TPZ0") || startsWith(bytes, "TPZ3") -> Result.Format("azw")
            startsWith(bytes, "AT&TFORM") -> Result.Format("djvu")
            startsWith(bytes, "{\\rtf") -> Result.Format("rtf")
            startsWith(bytes, "Rar!\u001a\u0007") -> Result.Format("cbr")
            startsWith(bytes, "PK\u0003\u0004") -> detectZip(file)
            ascii(bytes, 0, HEAD).contains("<FictionBook") -> Result.Format("fb2")
            isText(bytes) -> Result.Format("txt")
            else -> Result.Unknown
        }
    }

    private fun detectZip(file: File): Result {
        val zip = try {
            ZipFile(file)
        } catch (_: IOException) {
            return Result.Archive
        } catch (_: RuntimeException) {
            return Result.Archive
        }
        zip.use {
            val entries = zip.entries().toList()
            val epub = entries.firstOrNull { it.name == "mimetype" }?.let { entry ->
                runCatching {
                    entry.size <= MIMETYPE_LIMIT &&
                        zip.getInputStream(entry)
                            .use { String(it.readNBytes(MIMETYPE_LIMIT + 1), Charsets.ISO_8859_1) }
                            .trim { c -> c in WHITE } == "application/epub+zip"
                }.getOrDefault(false)
            } == true
            if (epub) return Result.Format("epub")
            if (entries.any { it.name.lowercase().endsWith(".fb2") }) return Result.Format("fb2.zip")
            if (entries.any { it.name == "word/document.xml" }) return Result.Format("docx")
            val files = entries.filterNot { it.name.endsWith("/") }
            val images = files.count { entry -> IMAGES.any { entry.name.lowercase().endsWith(it) } }
            return if (files.isNotEmpty() && images * 2 >= files.size) Result.Format("cbz") else Result.Archive
        }
    }

    private fun isHtml(bytes: ByteArray): Boolean {
        var i = if (startsWith(bytes, "ï»¿")) 3 else 0
        while (i < bytes.size && (bytes[i].toInt() and 0xff).toChar() in WHITE) i++
        val head = ascii(bytes, i, i + 16).lowercase()
        return HTML_STARTS.any(head::startsWith)
    }

    /** At least one byte, no NUL and valid UTF-8 in the head; a character cut by the limit counts as valid. */
    private fun isText(bytes: ByteArray): Boolean {
        if (bytes.isEmpty() || bytes.any { it.toInt() == 0 }) return false
        val decoder = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        return !decoder.decode(ByteBuffer.wrap(bytes), CharBuffer.allocate(bytes.size + 1), false).isError
    }

    private fun ascii(bytes: ByteArray, start: Int, end: Int): String {
        val from = minOf(start, bytes.size)
        val to = minOf(end, bytes.size)
        return String(bytes, from, maxOf(0, to - from), Charsets.ISO_8859_1)
    }

    private fun startsWith(bytes: ByteArray, signature: String, at: Int = 0): Boolean =
        bytes.size >= at + signature.length && ascii(bytes, at, at + signature.length) == signature

    private const val HEAD = 4096
    private const val MIMETYPE_LIMIT = 256
    private val WHITE = setOf(' ', '\t', '\n', '\r', '\u000C')
    private val IMAGES = listOf(".jpg", ".jpeg", ".png", ".webp", ".gif", ".avif")
    private val HTML_STARTS = listOf("<!doctype html", "<html", "<head", "<body")
}
