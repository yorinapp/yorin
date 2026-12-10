package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
import app.cash.sqldelight.coroutines.asFlow
import app.cash.sqldelight.coroutines.mapToList
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import shiori.domain.novel.model.NovelCategory
import shiori.domain.novel.repository.NovelCategoryRepository
import java.util.UUID

@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelCategoryRepositoryImpl(
    private val database: NovelDatabase,
) : NovelCategoryRepository {

    override suspend fun getAll(): List<NovelCategory> =
        database.novel_categoryQueries.getAll().awaitAsList().map { it.toDomain() }

    override fun getAllAsFlow(): Flow<List<NovelCategory>> =
        database.novel_categoryQueries.getAll().asFlow().mapToList(Dispatchers.IO)
            .map { rows -> rows.map { it.toDomain() } }

    override suspend fun create(name: String, flags: Long): Long =
        database.novel_categoryQueries.insert(name, flags, UUID.randomUUID().toString().lowercase()).awaitAsOne()

    override suspend fun rename(id: Long, name: String) {
        database.novel_categoryQueries.rename(name, id)
    }

    override suspend fun delete(id: Long) {
        database.novel_categoryQueries.delete(id)
    }

    override suspend fun reorder(ids: List<Long>) {
        database.transaction {
            ids.forEachIndexed { order, id -> database.novel_categoryQueries.setSort(order.toLong(), id) }
        }
    }

    override suspend fun setNovelCategories(novelId: Long, categoryIds: List<Long>) {
        database.transaction {
            database.novel_categoriesQueries.deleteByNovelId(novelId)
            categoryIds.distinct().forEach { database.novel_categoriesQueries.insert(novelId, it) }
        }
    }

    override suspend fun getNovelCategoryIds(novelId: Long): List<Long> =
        database.novel_categoriesQueries.getCategoryIds(novelId).awaitAsList()
}
