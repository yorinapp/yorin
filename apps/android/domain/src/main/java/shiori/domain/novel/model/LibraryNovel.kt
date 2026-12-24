package shiori.domain.novel.model

/** A library entry with the counts the library shows. */
data class LibraryNovel(
    val novel: Novel,
    val unread: Long,
    val readCount: Long,
    val totalChapters: Long,
    /** When a chapter was last read, 0 if never. */
    val lastRead: Long,
    /** Newest `date_fetch` among its chapters. */
    val latestFetch: Long,
    /** Empty means the default category. */
    val categoryIds: List<Long>,
    /** Unread chapters fetched after both the last read and the day it was added; a first sync never counts. */
    val newChapters: Long,
    /** 0..1 over the chapter list: read chapters plus the progress of the one in progress. */
    val progress: Double,
    /** When it was pinned to the top of the library (ms), 0 = not pinned; sort with `LibraryPins.pinnedFirst`. */
    val pinnedAt: Long = 0,
) {
    val id: Long get() = novel.id
}
