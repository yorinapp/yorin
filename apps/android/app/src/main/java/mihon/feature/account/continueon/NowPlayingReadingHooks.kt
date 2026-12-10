package mihon.feature.account.continueon

import yorin.account.Keys
import yorin.account.NowPlayingRecord

/**
 * Publishes what the reader reads (Continue on): a chapter opened or changed, the reader closing and finishing the
 * last chapter go out at once; page turns wait 15 s so paging through a chapter is one write.
 */
class NowPlayingReadingHooks(
    private val sink: NowPlayingSink,
    private val sourceId: Long,
    private val sourceName: String,
    private val mangaUrl: String,
    private val title: String,
    private val cover: String?,
) {
    /** A chapter as the reader holds it: its url, label and numbering. */
    class Unit(val url: String, val label: String)

    private var chapterUrl: String? = null
    private var last: NowPlayingRecord? = null

    /** The reader settled on [page] (0-based) of [chapter], which has [pageCount] pages; [isLastChapter] ends the title. */
    fun page(chapter: Unit, page: Int, pageCount: Int, isLastChapter: Boolean) {
        if (!sink.active) return
        val finished = isLastChapter && pageCount > 0 && page >= pageCount - 1
        val record = record(chapter, page, pageCount, finished)
        last = record
        when {
            finished || chapterUrl != chapter.url -> sink.publish(record)
            else -> sink.publishReadingLater(record)
        }
        chapterUrl = chapter.url
    }

    /** The reader closed: the last position goes out now. */
    fun close() {
        val record = last ?: return
        last = null
        if (sink.active) sink.publish(record.copy(at = sink.now()))
    }

    private fun record(chapter: Unit, page: Int, pageCount: Int, finished: Boolean) = NowPlayingRecord(
        deviceId = sink.deviceId,
        deviceName = "",
        kind = NowPlayingRecord.Kind.MANGA,
        itemKey = Keys.manga(sourceId, mangaUrl),
        unitKey = Keys.chapter(chapter.url),
        position = maxOf(0, page).toLong(),
        length = maxOf(0, pageCount).toLong(),
        state = if (finished) NowPlayingRecord.State.FINISHED else NowPlayingRecord.State.PAUSED,
        at = sink.now(),
        title = title,
        cover = cover,
        unitLabel = chapter.label,
        source = NowPlayingRecord.Origin(sourceId.toString(), sourceName),
    )
}
