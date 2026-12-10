package shiori.domain.novel.repository

import kotlinx.coroutines.flow.Flow
import shiori.domain.novel.model.NovelCategory

interface NovelCategoryRepository {

    suspend fun getAll(): List<NovelCategory>

    fun getAllAsFlow(): Flow<List<NovelCategory>>

    /** Appends a category after the last one. @return the new id. */
    suspend fun create(name: String, flags: Long = 0): Long

    suspend fun rename(id: Long, name: String)

    suspend fun delete(id: Long)

    /** Writes the order of every category to its position in [ids]. */
    suspend fun reorder(ids: List<Long>)

    /** Replaces a novel's categories. */
    suspend fun setNovelCategories(novelId: Long, categoryIds: List<Long>)

    suspend fun getNovelCategoryIds(novelId: Long): List<Long>
}
