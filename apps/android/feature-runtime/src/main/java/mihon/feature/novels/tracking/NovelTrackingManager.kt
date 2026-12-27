package mihon.feature.novels.tracking

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.data.track.TrackerManager
import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeSearchResult
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerErrors
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverTracker
import eu.kanade.tachiyomi.data.track.novel.NovelTrackerApi
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import eu.kanade.tachiyomi.data.track.novellist.NovelListTracker
import eu.kanade.tachiyomi.data.track.novelupdates.NovelUpdatesTracker
import kotlinx.coroutines.CancellationException
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository
import shiori.domain.novel.repository.NovelTrackRepository

/**
 * AniList, MyAnimeList, Hardcover, Novel Updates and NovelList for novels: search and bind a novel to an entry,
 * change status, progress and score, and push chapters read (forward only). The track is always saved here first;
 * a push that fails is reported to the caller and the next read or edit sends the current state again.
 */
@Inject
@SingleIn(AppScope::class)
class NovelTrackingManager(
    private val trackerManager: TrackerManager,
    private val hardcover: HardcoverTracker,
    private val novelUpdates: NovelUpdatesTracker,
    private val novelList: NovelListTracker,
    private val tracks: NovelTrackRepository,
    private val novels: NovelRepository,
    private val chapters: NovelChapterRepository,
) {

    /** What one push to one tracker did. */
    data class PushResult(val tracker: String, val error: Throwable? = null) {
        val ok: Boolean get() = error == null

        /** The login was refused: the user has to log in again in Settings › Tracking. */
        val authError: Boolean get() = error != null && AnimeTrackerErrors.isAuth(error)
    }

    /** Every novel tracker, logged in or not. Novel Updates and NovelList (websites) come last. */
    fun all(): List<NovelTrackerApi> = listOf(
        trackerManager.aniList.novelApi,
        trackerManager.myAnimeList.novelApi,
        hardcover.api,
        novelUpdates.api,
        novelList.api,
    )

    fun loggedIn(): List<NovelTrackerApi> = all().filter { it.isLoggedIn }

    fun api(trackerId: Long): NovelTrackerApi? = all().firstOrNull { it.trackerId == trackerId }

    suspend fun tracks(novelId: Long): List<NovelTrack> = tracks.getByNovelId(novelId)

    suspend fun search(api: NovelTrackerApi, query: String): List<AnimeSearchResult> = api.search(query)

    /**
     * Binds [novel] to [result]: the entry already on the user's list is taken as it is; otherwise it is added as
     * Reading (when chapters are read here) or Plan to read. Returns the stored track.
     */
    suspend fun bind(novel: Novel, api: NovelTrackerApi, result: AnimeSearchResult): NovelTrack {
        val now = System.currentTimeMillis()
        val local = NovelTrackingRules.localProgress(chapters.getByNovelId(novel.id))
        val chapterCount = chapters.getByNovelId(novel.id).size
        val total = if (api.totalFromNovel) chapterCount else result.totalEpisodes
        val existing = api.getEntry(result.remoteId, total)
        val track = if (existing != null) {
            val taken = NovelTrackingRules.fromRemote(
                NovelTrackingRules.fresh(
                    novel.id,
                    api.trackerId,
                    result.remoteId,
                    result.title,
                    total,
                    result.remoteUrl,
                    0,
                    now,
                ),
                existing,
            )
            // Chapters read here that the tracker doesn't have yet go forward
            val ahead = if (local > taken.lastChapterRead) NovelTrackingRules.onChapterRead(taken, local, now) else null
            ahead?.also { tracks.upsert(it) }?.let { push(it) }
            ahead ?: taken
        } else {
            val fresh = NovelTrackingRules.fresh(
                novel.id,
                api.trackerId,
                result.remoteId,
                result.title,
                total,
                result.remoteUrl,
                local,
                now,
            )
            val saved = api.save(fresh)
            fresh.copy(libraryId = saved.libraryId)
        }
        tracks.upsert(track)
        rememberIds(novel.id, api.trackerId, result)
        return track
    }

    /** Stores the tracker's id for the novel, as the other apps' matching uses it. */
    private suspend fun rememberIds(novelId: Long, trackerId: Long, result: AnimeSearchResult) {
        val provider = NovelTrackers.provider(trackerId) ?: return
        val ids = buildMap {
            put(provider, result.remoteId.toString())
            // AniList gives the MAL id too
            if (trackerId == NovelTrackers.ANILIST) result.malId?.let { put("mal", it.toString()) }
        }
        val known = novels.getExternalIds(novelId)
        novels.setExternalIds(novelId, ids.filterKeys { it !in known })
    }

    /** Stops tracking; [remote] also removes the entry from the tracker's list. */
    suspend fun unbind(track: NovelTrack, remote: Boolean): PushResult? {
        tracks.delete(track.novelId, track.trackerId)
        if (!remote) return null
        val api = api(track.trackerId) ?: return null
        return try {
            api.delete(track)
            PushResult(api.name)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            PushResult(api.name, e)
        }
    }

    suspend fun setStatus(track: NovelTrack, status: AnimeStatus): PushResult =
        edit(track) { NovelTrackingRules.withStatus(it, status, System.currentTimeMillis()) }

    suspend fun setProgress(track: NovelTrack, chapter: Int): PushResult =
        edit(track) { NovelTrackingRules.withProgress(it, chapter, System.currentTimeMillis()) }

    /** [personal] is a 1–10 score, null clears it. */
    suspend fun setScore(track: NovelTrack, personal: Int?): PushResult =
        edit(track) { it.copy(score = personal?.coerceIn(1, 10)?.toDouble() ?: 0.0) }

    /** Sends the stored track again, after a failed push. */
    suspend fun retry(track: NovelTrack): PushResult = push(track)

    private suspend fun edit(track: NovelTrack, transform: (NovelTrack) -> NovelTrack): PushResult {
        val next = transform(track)
        tracks.upsert(next)
        return push(next)
    }

    /**
     * Pushes [chapter] (just read) to every tracker the novel is bound to and that is logged in. Only a chapter
     * further than the tracker's moves it. Returns one result per tracker that was sent something.
     */
    suspend fun chapterRead(novelId: Long, chapter: NovelChapter): List<PushResult> {
        val number = NovelTrackingRules.trackerChapter(chapter.number) ?: return emptyList()
        val now = System.currentTimeMillis()
        return tracks.getByNovelId(novelId).mapNotNull { track ->
            val next = NovelTrackingRules.onChapterRead(track, number, now) ?: return@mapNotNull null
            if (api(track.trackerId)?.isLoggedIn != true) return@mapNotNull null
            tracks.upsert(next)
            push(next)
        }
    }

    /** [chapterRead] for the furthest of several chapters read at once (Mark previous as read). */
    suspend fun chaptersRead(novelId: Long, read: List<NovelChapter>): List<PushResult> =
        read.maxByOrNull { it.number }?.let { chapterRead(novelId, it) }.orEmpty()

    private suspend fun push(track: NovelTrack): PushResult {
        val api = api(track.trackerId) ?: return PushResult(NovelTrackers.initial(track.trackerId))
        if (!api.isLoggedIn) return PushResult(api.name)
        return try {
            val saved = api.save(track)
            if (saved.libraryId != null && saved.libraryId != track.libraryId) {
                tracks.upsert(track.copy(libraryId = saved.libraryId))
            }
            PushResult(api.name)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            PushResult(api.name, e)
        }
    }

    /** The list entry a track stands for, for the "tracker is ahead" case. */
    suspend fun remote(
        track: NovelTrack,
    ): AnimeListEntry? = api(track.trackerId)?.getEntry(track.remoteId, track.totalChapters.toInt())
}
