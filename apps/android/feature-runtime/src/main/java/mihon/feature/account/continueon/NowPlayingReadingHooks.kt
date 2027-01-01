package mihon.feature.account.continueon

import mihon.feature.discord.PresenceEvent
import mihon.feature.discord.PresenceSink
import yorin.account.Keys
import yorin.account.NowPlayingRecord

/**
 * Publishes what the reader reads (Continue on): a chapter opened or changed, the reader closing and finishing the
 * last chapter go out at once; page turns wait 15 s so paging through a chapter is one write. Discord presence gets the
 * same moments, with a gate of its own: it needs no account.
 */
class NowPlayingReadingHooks(
    private val sink: NowPlayingSink,
    private val sourceId: Long,
    private val sourceName: String,
    private val mangaUrl: String,
    private val title: String,
    private val cover: String?,
    private val presence: PresenceSink? = null,
    private val anilistId: Long? = null,
    private val adult: Boolean = false,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    /** A chapter as the reader holds it: its url, label, number (null when unrecognised) and name. */
    class Unit(val url: String, val label: String, val number: Double? = null, val name: String = "")

    private val openedAt = clock()

    private var chapterUrl: String? = null
    private var last: NowPlayingRecord? = null

    /** The reader settled on [page] (0-based) of [chapter], which has [pageCount] pages; [isLastChapter] ends the title. */
    fun page(chapter: Unit, page: Int, pageCount: Int, isLastChapter: Boolean) {
        present(chapter, page, pageCount, slow = chapterUrl == chapter.url)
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
        presence?.stop(reading = true)
        val record = last ?: return
        last = null
        if (sink.active) sink.publish(record.copy(at = sink.now()))
    }

    private fun present(chapter: Unit, page: Int, pageCount: Int, slow: Boolean) {
        val presence = presence ?: return
        if (!presence.active) return
        presence.update(
            PresenceEvent(
                kind = PresenceEvent.Kind.MANGA,
                title = title,
                episode = chapter.number?.takeIf { it >= 0 },
                unitTitle = chapter.name,
                page = page + 1,
                pageCount = pageCount,
                openedAtMs = openedAt,
                cover = cover,
                anilistId = anilistId,
                adult = adult,
            ),
            slow = slow,
        )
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
