package mihon.feature.novels.tracking

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelTrack
import kotlin.math.floor

/** What reading a chapter does to a tracker entry. Trackers only ever move forward, as for manga. */
object NovelTrackingRules {

    /** The tracker sheet's order: a book lists Hardcover first, any other novel lists it last (AniList first). */
    fun <T> order(items: List<T>, kind: NovelKind, trackerId: (T) -> Long): List<T> {
        val hardcover = { item: T -> trackerId(item) == NovelTrackers.HARDCOVER }
        return if (kind == NovelKind.BOOK) items.sortedByDescending(hardcover) else items.sortedBy(hardcover)
    }

    /** The chapter number a tracker counts: a whole number of at least 1, else null (extras are never sent). */
    fun trackerChapter(number: Double): Int? =
        number.takeIf { it >= 1 && it.isFinite() }?.let { floor(it).toInt() }

    /** The highest tracker chapter among the chapters read here. */
    fun localProgress(chapters: List<NovelChapter>): Int =
        chapters.filter { it.read }.mapNotNull { trackerChapter(it.number) }.maxOrNull() ?: 0

    /**
     * The entry after [chapter] was read, or null when nothing changes. Completed entries stay as they are.
     *
     * - The first chapter moves Plan to read / On hold / Dropped to Reading and sets the start date.
     * - The last chapter of a novel with a known count sets Completed and the finish date.
     */
    fun onChapterRead(track: NovelTrack, chapter: Int, now: Long): NovelTrack? {
        if (chapter < 1) return null
        val status = AnimeStatus.from(track.status)
        if (status == AnimeStatus.COMPLETED || chapter <= track.lastChapterRead) return null
        val rereading = status == AnimeStatus.REWATCHING
        val next = track.copy(
            lastChapterRead = chapter.toDouble(),
            status = if (rereading) track.status else AnimeStatus.WATCHING.value,
            startDate = if (track.startDate == 0L && !rereading) now else track.startDate,
        )
        val total = track.totalChapters.toInt()
        return if (total in 1..chapter) {
            next.copy(status = AnimeStatus.COMPLETED.value, finishDate = if (rereading) track.finishDate else now)
        } else {
            next
        }
    }

    /** A status picked in the tracking sheet: Completed fills the count and finish date, Reading the start. */
    fun withStatus(track: NovelTrack, status: AnimeStatus, now: Long): NovelTrack = when (status) {
        AnimeStatus.COMPLETED -> track.copy(
            status = status.value,
            lastChapterRead = track.totalChapters.takeIf { it > 0 }?.toDouble() ?: track.lastChapterRead,
            finishDate = track.finishDate.takeIf { it > 0 } ?: now,
            startDate = track.startDate.takeIf { it > 0 } ?: now,
        )
        AnimeStatus.WATCHING -> track.copy(status = status.value, startDate = track.startDate.takeIf { it > 0 } ?: now)
        AnimeStatus.REWATCHING -> track.copy(status = status.value, lastChapterRead = 0.0)
        else -> track.copy(status = status.value)
    }

    /** A chapter count set by hand in the sheet, with the same status rules as reading. */
    fun withProgress(track: NovelTrack, chapter: Int, now: Long): NovelTrack {
        val clamped = chapter.coerceAtLeast(0)
        if (clamped > track.lastChapterRead) onChapterRead(track, clamped, now)?.let { return it }
        return track.copy(lastChapterRead = clamped.toDouble())
    }

    /** A new track for an entry that is not on the user's list yet: Reading if chapters are read, else Plan to read. */
    fun fresh(
        novelId: Long,
        trackerId: Long,
        remoteId: Long,
        title: String,
        total: Int,
        url: String,
        localProgress: Int,
        now: Long,
    ): NovelTrack {
        val base = NovelTrack(
            id = -1,
            novelId = novelId,
            trackerId = trackerId,
            remoteId = remoteId,
            libraryId = null,
            title = title,
            lastChapterRead = 0.0,
            totalChapters = total.toLong(),
            status = AnimeStatus.PLAN_TO_WATCH.value,
            score = 0.0,
            remoteUrl = url,
            startDate = 0,
            finishDate = 0,
            private = false,
        )
        return if (localProgress > 0) {
            onChapterRead(base, localProgress, now) ?: base
        } else {
            base
        }
    }

    /** A remote entry as the local track, keeping the local ids. */
    fun fromRemote(local: NovelTrack, remote: AnimeListEntry): NovelTrack = local.copy(
        remoteId = remote.remoteId,
        libraryId = remote.libraryId ?: local.libraryId,
        title = remote.title.ifBlank { local.title },
        lastChapterRead = remote.progress.toDouble(),
        totalChapters = remote.totalEpisodes.toLong().takeIf { it > 0 } ?: local.totalChapters,
        status = remote.status.value,
        score = remote.score,
        remoteUrl = remote.remoteUrl.ifBlank { local.remoteUrl },
        startDate = remote.startDate,
        finishDate = remote.finishDate,
        private = remote.private,
    )
}
