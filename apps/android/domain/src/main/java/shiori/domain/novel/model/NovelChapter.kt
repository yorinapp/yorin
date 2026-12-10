package shiori.domain.novel.model

/**
 * A chapter of a novel. [number] and [volume] are -1 when unknown, [progress] is 0..1 within the chapter and
 * [locator] is opaque JSON written by the shared reader.
 */
data class NovelChapter(
    val id: Long,
    val novelId: Long,
    val url: String,
    val name: String,
    val number: Double,
    val volume: Double,
    val sourceOrder: Long,
    val dateUpload: Long,
    val dateFetch: Long,
    val read: Boolean,
    val bookmark: Boolean,
    val locator: String?,
    val progress: Double,
    val lastRead: Long,
    val downloaded: Boolean,
) {
    /** Whether a backup keeps this chapter when full chapter lists are off. */
    val hasState: Boolean get() = read || bookmark || locator != null || progress > 0

    companion object {
        fun create(url: String, name: String, number: Double = -1.0, volume: Double = -1.0) = NovelChapter(
            id = -1,
            novelId = -1,
            url = url,
            name = name,
            number = number,
            volume = volume,
            sourceOrder = 0,
            dateUpload = 0,
            dateFetch = 0,
            read = false,
            bookmark = false,
            locator = null,
            progress = 0.0,
            lastRead = 0,
            downloaded = false,
        )
    }
}

/** One reader progress write; [markRead] never clears the read mark. [readMs] is added to the history total. */
data class NovelProgress(
    val locator: String?,
    val progress: Double,
    val markRead: Boolean = false,
    val readMs: Long = 0,
)

data class NovelHistory(
    val id: Long,
    val chapterId: Long,
    val lastRead: Long,
    val readDurationMs: Long,
)

/** A history row with the novel it belongs to, for the Recents list. */
data class NovelRecent(
    val novelId: Long,
    val chapterId: Long,
    val lastRead: Long,
    val readDurationMs: Long,
)
