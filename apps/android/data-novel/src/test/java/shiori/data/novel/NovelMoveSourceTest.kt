package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.RestoredNovel

/** A source that changed its id (an IReader source, namespaced since) takes its saved novels along. */
class NovelMoveSourceTest {

    private class Env(val db: NovelDatabase) {
        val novels = NovelRepositoryImpl(db)
        val restore =
            NovelRestoreRepositoryImpl(db, novels, NovelTrackRepositoryImpl(db), NovelAnnotationRepositoryImpl(db))
    }

    private suspend fun env() = Env(inMemoryNovelDatabase())

    private fun entry(source: Long, favorite: Boolean) = RestoredNovel(
        Novel.create(source, "/n", "N").copy(favorite = favorite, dateAdded = 100),
        emptyMap(),
        emptyList(),
        emptyList(),
        emptyList(),
        emptyList(),
    )

    @Test
    fun `the novel keeps its row under the new id, and a second run changes nothing`() = runTest {
        val e = env()
        val id = e.novels.networkToLocal(Novel.create(5, "/n", "N")).id
        e.novels.setFavorite(id, true, emptyList(), 100)
        repeat(2) { e.novels.moveSource(5, 9) }
        e.novels.getBySourceAndUrl(9, "/n")!!.id shouldBe id
        e.novels.getLibrary().map { it.novel.sourceId } shouldBe listOf(9L)
        e.db.novel_syncQueries.getChanges().awaitAsList().map { it.key }.distinct() shouldBe listOf("9\n/n")
    }

    @Test
    fun `an untouched copy under the new id gives way, one the user has stays`() = runTest {
        val e = env()
        val (old) = e.restore.restore(listOf(entry(5, favorite = true)))
        e.novels.networkToLocal(Novel.create(9, "/n", "N"))
        e.novels.moveSource(5, 9)
        e.novels.getBySourceAndUrl(9, "/n")!!.id shouldBe old

        e.restore.restore(listOf(entry(5, favorite = true)))
        e.novels.moveSource(5, 9)
        e.novels.getLibrary().map { it.novel.sourceId }.sorted() shouldBe listOf(5L, 9L)
    }

    @Test
    fun `moving an id nothing is saved under does nothing`() = runTest {
        val e = env()
        e.novels.moveSource(5, 9)
        e.novels.getLibrary().shouldBeEmpty()
    }
}
