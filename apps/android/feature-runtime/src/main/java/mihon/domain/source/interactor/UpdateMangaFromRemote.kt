package mihon.domain.source.interactor

import dev.zacsweers.metro.Inject
import eu.kanade.domain.chapter.interactor.SyncChaptersWithSource
import eu.kanade.domain.chapter.model.toSChapter
import eu.kanade.domain.manga.model.hasCustomCover
import eu.kanade.domain.manga.model.toSManga
import eu.kanade.tachiyomi.data.cache.CoverCache
import eu.kanade.tachiyomi.data.download.DownloadManager
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.SManga
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import logcat.LogPriority
import mihon.domain.source.health.SourceHealthRecorder
import mihon.domain.source.health.SourceOperation
import mihon.domain.source.health.recording
import mihon.domain.source.models.RemoteMangaUpdate
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.chapter.repository.ChapterRepository
import tachiyomi.domain.library.service.LibraryPreferences
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.model.MangaRemoteUpdate
import tachiyomi.domain.manga.repository.MangaRepository
import tachiyomi.domain.source.service.SourceManager
import tachiyomi.source.local.isLocal
import kotlin.time.Clock
import kotlin.time.Instant

@Inject
class UpdateMangaFromRemote(
    private val sourceManager: SourceManager,
    private val chapterRepository: ChapterRepository,
    private val mangaRepository: MangaRepository,
    private val syncChaptersWithSource: SyncChaptersWithSource,
    private val coverCache: CoverCache,
    private val libraryPreferences: LibraryPreferences,
    private val downloadManager: DownloadManager,
    private val sourceHealth: SourceHealthRecorder,
) {
    suspend operator fun invoke(
        manga: Manga,
        fetchDetails: Boolean = false,
        fetchChapters: Boolean = false,
        manualFetch: Boolean = false,
        fetchWindow: ClosedRange<Instant>? = null,
        operation: SourceOperation = SourceOperation.Details,
    ): Result<RemoteMangaUpdate> {
        val source = sourceManager.getOrStub(manga.source)
        return invoke(
            source = source,
            manga = manga,
            fetchDetails = fetchDetails,
            fetchChapters = fetchChapters,
            manualFetch = manualFetch,
            operation = operation,
        )
    }

    suspend operator fun invoke(
        source: Source,
        manga: Manga,
        fetchDetails: Boolean = false,
        fetchChapters: Boolean = false,
        manualFetch: Boolean = false,
        fetchWindow: ClosedRange<Instant>? = null,
        operation: SourceOperation = SourceOperation.Details,
    ): Result<RemoteMangaUpdate> = withContext(Dispatchers.IO) {
        try {
            try {
                update(source, manga, fetchDetails, fetchChapters, manualFetch, fetchWindow, operation)
            } catch (e: StaleLinkException) {
                // The source can't find the series from what is stored: ask it where the series is now
                val relinked = relink(source, manga) ?: throw e.cause
                update(source, relinked, fetchDetails, fetchChapters, manualFetch, fetchWindow, operation)
            }.let(Result.Companion::success)
        } catch (e: Exception) {
            logcat(LogPriority.ERROR, e)
            Result.failure(e)
        }
    }

    private suspend fun update(
        source: Source,
        manga: Manga,
        fetchDetails: Boolean,
        fetchChapters: Boolean,
        manualFetch: Boolean,
        fetchWindow: ClosedRange<Instant>?,
        operation: SourceOperation,
    ): RemoteMangaUpdate {
        val chapters = chapterRepository.getChapterByMangaId(manga.id)
            .sortedBy { it.sourceOrder }
        // Only an error of the source's own call can mean a stale link; one from our code (an NPE in the database
        // layer, say) must not trigger a relink
        val update = try {
            sourceHealth.recording(source.id, operation) {
                source.getMangaUpdate(
                    manga = manga.toSManga(),
                    chapters = chapters.map(Chapter::toSChapter),
                    fetchDetails = fetchDetails,
                    fetchChapters = fetchChapters,
                )
            }
        } catch (e: Exception) {
            if (e !is CancellationException && SeriesRelink.isStaleLink(e)) throw StaleLinkException(e)
            throw e
        }
        awaitUpdateFromSource(manga, update.manga, manualFetch)
        val newChapters = syncChaptersWithSource.await(
            rawSourceChapters = update.chapters,
            manga = manga,
            source = source,
            manualFetch = manualFetch,
            fetchWindow = fetchWindow,
        )
        val updatedManga = mangaRepository.getMangaById(manga.id)
        return RemoteMangaUpdate(manga = updatedManga, newChapters = newChapters)
    }

    /**
     * The entry as the source lists it now: found by an exact title, it takes the url and memo the source gives, so
     * a series saved before the source changed how it addresses series (or before it wrote a memo) works again. Null
     * when the source doesn't list it, lists the title twice, or another entry already has that url.
     */
    private suspend fun relink(source: Source, manga: Manga): Manga? {
        val found = try {
            source.getSearchManga(1, manga.title, source.getFilterList()).mangas
        } catch (e: Exception) {
            if (e is CancellationException) throw e
            return null
        }
        val match = SeriesRelink.match(manga.title, found, manga.author) ?: return null
        if (match.url == manga.url && match.memo == manga.memo) return null
        if (match.url != manga.url) {
            val other = mangaRepository.getMangaByUrlAndSourceId(match.url, source.id)
            // An entry nobody uses (not in the library, nothing read, no history) is taken over by this one
            if (other != null && other.id != manga.id && !mangaRepository.deleteIfUnused(other.id)) return null
        }
        if (!mangaRepository.updateRemoteLocation(manga.id, match.url, match.memo)) return null
        return manga.copy(url = match.url, memo = match.memo)
    }

    private suspend fun awaitUpdateFromSource(
        localManga: Manga,
        remoteManga: SManga,
        manualFetch: Boolean,
    ): Boolean {
        val remoteTitle = try {
            remoteManga.title
        } catch (_: UninitializedPropertyAccessException) {
            ""
        }

        // if the manga isn't a favorite (or 'update titles' preference is enabled), set its title from source and update in db
        val title =
            if (remoteTitle.isNotEmpty() && (!localManga.favorite || libraryPreferences.updateMangaTitles.get())) {
                remoteTitle
            } else {
                null
            }

        val coverLastModified = when {
            // Never refresh covers if the url is empty to avoid "losing" existing covers
            remoteManga.thumbnail_url.isNullOrEmpty() -> null
            !manualFetch && localManga.thumbnailUrl == remoteManga.thumbnail_url -> null
            localManga.isLocal() -> Clock.System.now()
            localManga.hasCustomCover(coverCache) -> {
                coverCache.deleteFromCache(localManga, false)
                null
            }
            else -> {
                coverCache.deleteFromCache(localManga, false)
                Clock.System.now()
            }
        }

        val thumbnailUrl = remoteManga.thumbnail_url?.takeIf { it.isNotEmpty() }

        val success = mangaRepository.updateRemote(
            MangaRemoteUpdate(
                id = localManga.id,
                title = title,
                coverLastModified = coverLastModified,
                author = remoteManga.author,
                artist = remoteManga.artist,
                description = remoteManga.description,
                genre = remoteManga.getGenres(),
                thumbnailUrl = thumbnailUrl,
                status = remoteManga.status.toLong(),
                updateStrategy = remoteManga.update_strategy,
                initialized = true,
                memo = remoteManga.memo,
            ),
        )
        if (success && title != null) {
            downloadManager.renameManga(localManga, title)
        }
        return success
    }
}

/** The source's own call failed in a way that says the stored link is stale; [cause] is the original error. */
private class StaleLinkException(override val cause: Exception) : Exception(cause)
