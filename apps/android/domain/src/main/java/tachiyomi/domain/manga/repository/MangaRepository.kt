package tachiyomi.domain.manga.repository

import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.json.JsonObject
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.model.MangaRemoteUpdate
import tachiyomi.domain.manga.model.MangaUpdate
import tachiyomi.domain.manga.model.MangaWithChapterCount

interface MangaRepository {

    suspend fun getMangaById(id: Long): Manga

    fun getMangaByIdAsFlow(id: Long): Flow<Manga>

    suspend fun getMangaByUrlAndSourceId(url: String, sourceId: Long): Manga?

    fun getMangaByUrlAndSourceIdAsFlow(url: String, sourceId: Long): Flow<Manga?>

    suspend fun getFavorites(): List<Manga>

    suspend fun getReadMangaNotInLibrary(): List<Manga>

    suspend fun getLibraryManga(): List<LibraryManga>

    fun getLibraryMangaAsFlow(): Flow<List<LibraryManga>>

    fun getFavoritesBySourceId(sourceId: Long): Flow<List<Manga>>

    suspend fun getDuplicateLibraryManga(id: Long, title: String): List<MangaWithChapterCount>

    suspend fun getUpcomingManga(
        statuses: Set<Long>,
        excludedCategories: List<Long>,
        includedCategories: List<Long>,
    ): Flow<List<Manga>>

    suspend fun resetViewerFlags(): Boolean

    suspend fun deleteNonLibraryManga(sourceIds: List<Long>, keepReadManga: Boolean)

    suspend fun setMangaCategories(mangaId: Long, categoryIds: List<Long>)

    suspend fun getExcludedScanlators(mangaId: Long): Set<String>

    suspend fun getExcludedScanlatorsByMangaIds(mangaIds: List<Long>): Map<Long, List<String>>

    fun getExcludedScanlatorsAsFlow(mangaId: Long): Flow<Set<String>>

    suspend fun setExcludedScanlators(mangaId: Long, excludedScanlators: Set<String>)

    suspend fun update(update: MangaUpdate): Boolean

    suspend fun updateRemote(update: MangaRemoteUpdate): Boolean

    /** Deletes the entry only if it isn't a favorite and has no chapter read and no history. */
    suspend fun deleteIfUnused(id: Long): Boolean

    /**
     * Points an entry at where its source now keeps it: the [url] and [memo] the source gave for it, which the source
     * reads to build its pages. Library data stays.
     */
    suspend fun updateRemoteLocation(id: Long, url: String, memo: JsonObject): Boolean

    suspend fun updateAll(mangaUpdates: List<MangaUpdate>): Boolean

    suspend fun insertNetworkManga(manga: List<Manga>): List<Manga>

    /**
     * Pin times of the pinned library titles, by manga id (`contracts/fixtures/library/README.md`). Sort with
     * `shiori.domain.library.LibraryPins.pinnedFirst` after the active sort.
     */
    suspend fun getPins(): Map<Long, Long> = emptyMap()

    fun getPinsAsFlow(): Flow<Map<Long, Long>> = throw UnsupportedOperationException()

    /**
     * Pins [ids] at [pinnedAt] (ms, the sync clock) or unpins them ([pinnedAt] 0). Titles not in the library are
     * never pinned.
     */
    suspend fun setPinned(ids: List<Long>, pinnedAt: Long): Unit = throw UnsupportedOperationException()
}
