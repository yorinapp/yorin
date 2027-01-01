package mihon.feature.novels

import shiori.domain.novel.model.NovelChapter

/** What the title page and the Continue button derive from a chapter list. */
object NovelDetailLogic {

    /**
     * The chapter Continue opens: the one in progress (the most recently read unfinished one), else the first unread
     * chapter after the last read one, else the first unread, else the first.
     */
    fun resume(chapters: List<NovelChapter>): NovelChapter? {
        if (chapters.isEmpty()) return null
        val ordered = chapters.sortedBy { it.sourceOrder }
        ordered.filter { !it.read && (it.progress > 0 || it.locator != null) }.maxByOrNull { it.lastRead }
            ?.let { return it }
        val lastRead = ordered.indexOfLast { it.read }
        return ordered.drop(lastRead + 1).firstOrNull { !it.read }
            ?: ordered.firstOrNull { !it.read }
            ?: ordered.first()
    }

    /** Whether Continue starts a book or resumes one. */
    fun hasStarted(chapters: List<NovelChapter>): Boolean = chapters.any { it.read || it.progress > 0 }

    /** The download's whole percent, or null while the size is unknown. */
    fun downloadPercent(bytes: Long, total: Long?): Int? {
        if (total == null || total <= 0) return null
        return (bytes.coerceAtLeast(0) * 100 / total).toInt().coerceIn(0, 100)
    }

    /** 0..1 over the chapter list: read chapters plus the progress of the unfinished ones. */
    fun progress(chapters: List<NovelChapter>): Double {
        if (chapters.isEmpty()) return 0.0
        return chapters.sumOf { if (it.read) 1.0 else it.progress.coerceIn(0.0, 1.0) } / chapters.size
    }

    /** Minutes still to read, with [chapterWords] for a chapter nothing is known about. */
    fun minutesLeft(
        chapters: List<NovelChapter>,
        wordsPerMinute: Double,
        chapterWords: Int = NovelReadingMath.FALLBACK_CHAPTER_WORDS,
    ): Double {
        val chaptersLeft = chapters.sumOf { if (it.read) 0.0 else 1.0 - it.progress.coerceIn(0.0, 1.0) }
        return NovelReadingMath.minutes(chaptersLeft * chapterWords, wordsPerMinute)
    }

    /** The rows to show: [query] matched on the name, the chapters in source order or reversed. */
    fun visible(
        chapters: List<NovelChapter>,
        query: String,
        oldestFirst: Boolean,
        downloadedOnly: Boolean,
    ): List<NovelChapter> {
        val text = query.trim()
        val shown = chapters
            .filter { !downloadedOnly || it.downloaded }
            .filter { text.isEmpty() || it.name.contains(text, ignoreCase = true) }
            .sortedBy { it.sourceOrder }
        return if (oldestFirst) shown else shown.reversed()
    }

    /** Chapter ids up to and including [chapter] in source order, for "Mark previous as read". */
    fun previousIds(chapters: List<NovelChapter>, chapter: NovelChapter): List<Long> =
        chapters.filter { it.sourceOrder < chapter.sourceOrder }.map { it.id }

    /** The next [count] chapters from [from] that are not read and not downloaded, for "Download next". */
    fun nextToDownload(chapters: List<NovelChapter>, from: NovelChapter?, count: Int): List<NovelChapter> {
        val ordered = chapters.sortedBy { it.sourceOrder }
        val start = from?.let { target -> ordered.indexOfFirst { it.id == target.id } }?.coerceAtLeast(0) ?: 0
        return ordered.drop(start).filter { !it.read && !it.downloaded }.take(count)
    }
}
