package shiori.domain.novel.model

/** A novel read from a backup, with its children; ids are -1 and category ids are already local ones. */
data class RestoredNovel(
    val novel: Novel,
    val externalIds: Map<String, String>,
    val chapters: List<NovelChapter>,
    val categoryIds: List<Long>,
    val history: List<RestoredNovelHistory>,
    val tracks: List<NovelTrack>,
    /** Raw from the backup (ids -1); the restore skips unknown kinds and colours. */
    val annotations: List<NovelAnnotation> = emptyList(),
    /** The backup's pin (ms), 0 = none; merged with the device's by `LibraryPins.restored`. */
    val pinnedAt: Long = 0,
)

data class RestoredNovelHistory(val chapterUrl: String, val lastRead: Long, val readDurationMs: Long)
