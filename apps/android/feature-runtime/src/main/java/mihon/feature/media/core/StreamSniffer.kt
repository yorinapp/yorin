package mihon.feature.media.core

/**
 * Tells what a stream is from what its server answered, for URLs that say nothing (no extension, a redirector).
 * The Content-Type is trusted first, the first bytes second; an HTML page is reported apart so a blocked request
 * (a Cloudflare or error page) isn't tried as a video.
 */
object StreamSniffer {
    /** What the first request of a stream found. */
    sealed interface Verdict {
        data class Container(val container: StreamContainer) : Verdict

        /** A web page, not media: the host refused the request or sent its error page. */
        data object Html : Verdict

        /** The host answered with an error status. */
        data class Refused(val code: Int) : Verdict

        data object Unknown : Verdict
    }

    /** The container a Content-Type names, or null when it names none. */
    fun fromContentType(contentType: String?): StreamContainer? {
        val type = contentType?.substringBefore(';')?.trim()?.lowercase().orEmpty()
        return when {
            type.isEmpty() -> null
            type == "application/vnd.apple.mpegurl" || type == "application/x-mpegurl" ||
                type == "audio/mpegurl" || type == "audio/x-mpegurl" -> StreamContainer.HLS
            type == "video/mp4" || type == "video/quicktime" || type == "video/x-m4v" -> StreamContainer.MP4
            type == "video/x-matroska" || type == "video/webm" -> StreamContainer.MKV
            else -> null
        }
    }

    /** The container the first bytes of the body show, or null when they show none. */
    fun fromBytes(head: ByteArray): StreamContainer? {
        val text = head.copyOf(minOf(head.size, MAX_TEXT)).toString(Charsets.ISO_8859_1)
            .trimStart('\uFEFF', ' ', '\r', '\n', '\t')
        return when {
            text.startsWith("#EXTM3U") -> StreamContainer.HLS
            // MKV and WebM begin with the EBML magic
            head.size >= 4 && head[0] == 0x1A.toByte() && head[1] == 0x45.toByte() &&
                head[2] == 0xDF.toByte() && head[3] == 0xA3.toByte() -> StreamContainer.MKV
            // ISO base media: a size, then "ftyp" (or "moov"/"mdat"/"free" when the file starts there)
            head.size >= 8 && head.copyOfRange(4, 8).toString(Charsets.ISO_8859_1) in MP4_BOXES -> StreamContainer.MP4
            else -> null
        }
    }

    private fun looksLikeHtml(head: ByteArray): Boolean {
        val text = head.copyOf(minOf(head.size, MAX_TEXT)).toString(Charsets.ISO_8859_1)
            .trimStart('\uFEFF', ' ', '\r', '\n', '\t').lowercase()
        return text.startsWith("<!doctype html") || text.startsWith("<html") || text.startsWith("<head") ||
            text.startsWith("<body")
    }

    /** Combines the answer's status, Content-Type and first bytes. */
    fun verdict(code: Int, contentType: String?, head: ByteArray): Verdict {
        if (code in REFUSALS || code >= 500) return Verdict.Refused(code)
        if (code >= 400) return Verdict.Unknown
        fromBytes(head)?.let { return Verdict.Container(it) }
        if (looksLikeHtml(head) || contentType?.substringBefore(';')?.trim()?.lowercase() == "text/html") {
            return Verdict.Html
        }
        if (code in 200..299) fromContentType(contentType)?.let { return Verdict.Container(it) }
        return Verdict.Unknown
    }

    private const val MAX_TEXT = 64

    /** Statuses that mean the host won't serve the stream (others, such as 416 for the probe's Range, say nothing). */
    private val REFUSALS = setOf(401, 403, 404, 410, 429)
    private val MP4_BOXES = setOf("ftyp", "moov", "mdat", "free", "styp")
}
