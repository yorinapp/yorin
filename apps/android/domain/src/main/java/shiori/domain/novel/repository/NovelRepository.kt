package shiori.domain.novel.repository

import kotlinx.coroutines.flow.Flow
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelDetails
import shiori.domain.novel.model.NovelKind

interface NovelRepository {

    suspend fun getById(id: Long): Novel?

    suspend fun getBySourceAndUrl(sourceId: Long, url: String): Novel?

    /** A re-imported book's restored entry. */
    suspend fun getByFileSha256(sha256: String): Novel?

    /**
     * The stored novel for a source listing entry, inserted if new. A known novel keeps its data, except a missing
     * cover is filled in.
     */
    suspend fun networkToLocal(novel: Novel): Novel

    /** Applies what a source's details call returned and marks the novel initialized. */
    suspend fun updateWithDetails(id: Long, details: NovelDetails, now: Long = System.currentTimeMillis()): Novel?

    /** Inserts a novel with `id < 0`, else updates it; returns the stored novel. */
    suspend fun save(novel: Novel): Novel

    /** Adding stamps `date_added` and sets [categoryIds]; removing clears the categories. */
    suspend fun setFavorite(
        id: Long,
        favorite: Boolean,
        categoryIds: List<Long> = emptyList(),
        now: Long = System.currentTimeMillis(),
    )

    suspend fun delete(id: Long)

    /** The library, optionally of some [kinds] only, with chapter counts and progress. */
    suspend fun getLibrary(kinds: Set<NovelKind>? = null): List<LibraryNovel>

    fun getLibraryAsFlow(kinds: Set<NovelKind>? = null): Flow<List<LibraryNovel>>

    /** Replaces the given providers' ids; others are kept. */
    suspend fun setExternalIds(novelId: Long, ids: Map<String, String>)

    suspend fun getExternalIds(novelId: Long): Map<String, String>

    /**
     * Pins [ids] at [pinnedAt] (ms, the sync clock) or unpins them ([pinnedAt] 0). Novels not in the library are
     * never pinned (`contracts/fixtures/library/README.md`).
     */
    suspend fun setPinned(ids: List<Long>, pinnedAt: Long): Unit = throw UnsupportedOperationException()

    /**
     * Moves the novels saved under source [from] to [to], with their sync stamps; a source changed its id. Where both
     * ids have the same novel, the one with nothing of the user's is deleted; if both have, the old one stays.
     */
    suspend fun moveSource(from: Long, to: Long): Unit = throw UnsupportedOperationException()
}
