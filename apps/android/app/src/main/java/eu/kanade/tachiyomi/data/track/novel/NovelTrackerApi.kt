package eu.kanade.tachiyomi.data.track.novel

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.SavedEntry
import shiori.domain.media.model.MediaTrack
import shiori.domain.novel.model.NovelTrack

/**
 * One novel tracker on the same login as its manga tracker. Entries and results reuse the anime tracker types
 * ([AnimeListEntry.progress] is chapters read, [AnimeSearchResult.totalEpisodes] the chapter count); the list
 * statuses are the manga reading statuses (1 reading … 6 rereading), which `AnimeStatus` carries by value.
 */
interface NovelTrackerApi {
    val trackerId: Long
    val name: String
    val isLoggedIn: Boolean

    /** Novels only: results of other kinds are left out. */
    suspend fun search(query: String): List<AnimeSearchResult>

    /** The user's entry for [remoteId], or null when it is not on their list. */
    suspend fun getEntry(remoteId: Long): AnimeListEntry?

    /**
     * [getEntry] for a novel with [totalChapters] chapters: a tracker that counts pages converts its progress through
     * the chapter count.
     */
    suspend fun getEntry(remoteId: Long, totalChapters: Int): AnimeListEntry? = getEntry(remoteId)

    /** The tracker has no chapter count of its own: the novel's chapter count is the entry's total. */
    val totalFromNovel: Boolean get() = false

    /** Creates or updates the entry from [track]; returns the remote library id and update time. */
    suspend fun save(track: NovelTrack): SavedEntry

    suspend fun delete(track: NovelTrack)

    /** The user's novels (no manga), for Import from trackers. */
    suspend fun list(): List<AnimeListEntry>
}

/** Tracker ids as stored in `novel_track.tracker_id` (docs/media-backup-format.md). */
object NovelTrackers {
    const val MAL = 1L
    const val ANILIST = 2L
    const val HARDCOVER = 7702L

    fun initial(trackerId: Long): String = when (trackerId) {
        MAL -> "MAL"
        ANILIST -> "AL"
        HARDCOVER -> "HC"
        else -> "?"
    }

    /** The provider name in `novel_external_id`. */
    fun provider(trackerId: Long): String? = when (trackerId) {
        MAL -> "mal"
        ANILIST -> "anilist"
        HARDCOVER -> "hardcover"
        else -> null
    }
}

/**
 * A novel track in the shape the media tracking requests and sheet use, with chapters read as
 * [MediaTrack.lastEpisodeSeen]; [mediaId] carries the novel's id.
 */
fun NovelTrack.asMediaTrack() = MediaTrack(
    id = id,
    mediaId = novelId,
    trackerId = trackerId,
    remoteId = remoteId,
    libraryId = libraryId,
    title = title,
    lastEpisodeSeen = lastChapterRead,
    totalEpisodes = totalChapters,
    status = status,
    score = score,
    remoteUrl = remoteUrl,
    startDate = startDate,
    finishDate = finishDate,
    private = private,
)

fun MediaTrack.asNovelTrack() = NovelTrack(
    id = id,
    novelId = mediaId,
    trackerId = trackerId,
    remoteId = remoteId,
    libraryId = libraryId,
    title = title,
    lastChapterRead = lastEpisodeSeen,
    totalChapters = totalEpisodes,
    status = status,
    score = score,
    remoteUrl = remoteUrl,
    startDate = startDate,
    finishDate = finishDate,
    private = private,
)
