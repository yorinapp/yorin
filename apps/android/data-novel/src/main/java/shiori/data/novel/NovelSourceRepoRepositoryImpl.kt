package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOneOrNull
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import shiori.domain.novel.model.NovelSourceRepo
import shiori.domain.novel.repository.NovelSourceRepoRepository

@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelSourceRepoRepositoryImpl(
    private val database: NovelDatabase,
) : NovelSourceRepoRepository {

    override suspend fun getAll(): List<NovelSourceRepo> =
        database.novel_source_repoQueries.getAll().awaitAsList().map { it.toDomain() }

    override suspend fun save(url: String, name: String, kind: String, now: Long) {
        database.transaction {
            val queries = database.novel_source_repoQueries
            if (queries.getByUrl(url).awaitAsOneOrNull() != null) {
                queries.update(name, kind, url)
            } else {
                queries.insert(url, name, kind, now)
            }
        }
    }

    override suspend fun remove(url: String) {
        database.novel_source_repoQueries.delete(url)
    }

    override suspend fun reorder(urls: List<String>) {
        database.transaction {
            urls.forEachIndexed { position, url ->
                database.novel_source_repoQueries.setPosition(position.toLong(), url)
            }
        }
    }
}
