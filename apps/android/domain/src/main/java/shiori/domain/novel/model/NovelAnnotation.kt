package shiori.domain.novel.model

/**
 * A bookmark with a location or a highlight, with its note (`docs/NOVELS_PLAN.md`, "Annotations"). One per
 * (novel, chapter url, locator, kind).
 *
 * @property locator the shared reader's locator JSON.
 * @property kind [KIND_BOOKMARK] or [KIND_HIGHLIGHT]; stored and backed up as is.
 * @property color 0..[MAX_COLOR], an index into the reader's highlight palette.
 * @property text the quoted text, at most [MAX_TEXT_LENGTH] code points.
 */
data class NovelAnnotation(
    val id: Long,
    val novelId: Long,
    val chapterUrl: String,
    val locator: String,
    val kind: Long,
    val color: Long,
    val text: String,
    val note: String,
    val createdAt: Long,
    val updatedAt: Long,
) {
    companion object {
        const val KIND_BOOKMARK = 0L
        const val KIND_HIGHLIGHT = 1L
        const val MAX_COLOR = 3L
        const val MAX_TEXT_LENGTH = 1000

        fun isKnownKind(kind: Long) = kind == KIND_BOOKMARK || kind == KIND_HIGHLIGHT

        /** [text] cut to [MAX_TEXT_LENGTH] code points, the same count on every platform. */
        fun clampText(text: String): String =
            if (text.codePointCount(0, text.length) <= MAX_TEXT_LENGTH) {
                text
            } else {
                text.substring(0, text.offsetByCodePoints(0, MAX_TEXT_LENGTH))
            }

        fun create(
            novelId: Long,
            chapterUrl: String,
            locator: String,
            kind: Long = KIND_BOOKMARK,
            color: Long = 0,
            text: String = "",
            note: String = "",
        ) = NovelAnnotation(
            id = -1,
            novelId = novelId,
            chapterUrl = chapterUrl,
            locator = locator,
            kind = kind,
            color = color,
            text = text,
            note = note,
            createdAt = 0,
            updatedAt = 0,
        )
    }
}
