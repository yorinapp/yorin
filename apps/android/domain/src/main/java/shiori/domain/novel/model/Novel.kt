package shiori.domain.novel.model

/**
 * A web novel, light novel or book. A book imported from a file has [filePath] set (never backed up) and the
 * local-books source id; [fileSha256] matches a re-imported file to a restored entry.
 */
data class Novel(
    val id: Long,
    val sourceId: Long,
    val url: String,
    val title: String,
    val author: String?,
    val artist: String?,
    val description: String?,
    val genre: List<String>,
    val status: Long,
    val coverUrl: String?,
    val kind: NovelKind,
    val favorite: Boolean,
    val dateAdded: Long,
    val lastUpdate: Long,
    val initialized: Boolean,
    val viewerFlags: Long,
    val chapterFlags: Long,
    val filePath: String?,
    val fileSha256: String?,
) {
    companion object {
        fun create(sourceId: Long, url: String, title: String, kind: NovelKind = NovelKind.WEB) = Novel(
            id = -1,
            sourceId = sourceId,
            url = url,
            title = title,
            author = null,
            artist = null,
            description = null,
            genre = emptyList(),
            status = 0,
            coverUrl = null,
            kind = kind,
            favorite = false,
            dateAdded = 0,
            lastUpdate = 0,
            initialized = false,
            viewerFlags = 0,
            chapterFlags = 0,
            filePath = null,
            fileSha256 = null,
        )
    }
}

/** What a source's details call returned; null fields keep what is stored. */
data class NovelDetails(
    val title: String? = null,
    val author: String? = null,
    val artist: String? = null,
    val description: String? = null,
    val genres: List<String>? = null,
    val status: Long? = null,
    val coverUrl: String? = null,
)
