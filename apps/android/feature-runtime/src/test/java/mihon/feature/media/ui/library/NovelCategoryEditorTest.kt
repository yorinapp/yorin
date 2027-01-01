package mihon.feature.media.ui.library

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelCategory
import shiori.domain.novel.repository.NovelCategoryRepository

class NovelCategoryEditorTest {

    private class Fake : NovelCategoryRepository {
        val rows = mutableListOf<NovelCategory>()
        private var next = 1L
        override suspend fun getAll() = rows.toList()
        override fun getAllAsFlow(): Flow<List<NovelCategory>> = flowOf(rows.toList())
        override suspend fun create(name: String, flags: Long): Long {
            val id = next++
            rows += NovelCategory(id, name, rows.size.toLong(), flags, "u$id")
            return id
        }
        override suspend fun rename(id: Long, name: String) {
            rows.replaceAll { if (it.id == id) it.copy(name = name) else it }
        }
        override suspend fun delete(id: Long) {
            rows.removeAll { it.id == id }
        }
        override suspend fun reorder(ids: List<Long>) {
            rows.replaceAll { it.copy(order = ids.indexOf(it.id).toLong()) }
        }
        override suspend fun setNovelCategories(novelId: Long, categoryIds: List<Long>) = Unit
        override suspend fun getNovelCategoryIds(novelId: Long) = emptyList<Long>()
    }

    @Test
    fun `create trims and refuses blank and duplicate names`() = runTest {
        val repo = Fake()
        val editor = NovelCategoryEditor(repo)
        editor.create("  Reading ") shouldBe NovelCategoryEditor.Result.OK
        editor.create("reading") shouldBe NovelCategoryEditor.Result.EXISTS
        editor.create("   ") shouldBe NovelCategoryEditor.Result.BLANK
        repo.rows.map { it.name } shouldBe listOf("Reading")
    }

    @Test
    fun `rename may keep its own name but not take another`() = runTest {
        val repo = Fake()
        val editor = NovelCategoryEditor(repo)
        editor.create("A")
        editor.create("B")
        editor.rename(1, "a") shouldBe NovelCategoryEditor.Result.OK
        editor.rename(1, "B") shouldBe NovelCategoryEditor.Result.EXISTS
        repo.rows.first { it.id == 1L }.name shouldBe "a"
    }

    @Test
    fun `move rewrites the order`() = runTest {
        val repo = Fake()
        val editor = NovelCategoryEditor(repo)
        listOf("A", "B", "C").forEach { editor.create(it) }
        editor.move(3, 0)
        repo.getAll().sortedBy { it.order }.map { it.name } shouldBe listOf("C", "A", "B")
        editor.delete(1)
        repo.rows.map { it.name } shouldBe listOf("B", "C")
    }
}
