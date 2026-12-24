package shiori.data.novel

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.RestoredNovel

/** Pins in the novel database (`contracts/fixtures/library/README.md`). */
class NovelPinTest {

    private class Env(db: NovelDatabase) {
        val novels = NovelRepositoryImpl(db)
        val restore =
            NovelRestoreRepositoryImpl(db, novels, NovelTrackRepositoryImpl(db), NovelAnnotationRepositoryImpl(db))
        val account = AccountNovelSource(db)
    }

    private suspend fun env() = Env(inMemoryNovelDatabase())

    private fun entry(pin: Long, favorite: Boolean = true) = RestoredNovel(
        Novel.create(5, "/n", "N").copy(favorite = favorite, dateAdded = 100),
        emptyMap(),
        emptyList(),
        emptyList(),
        emptyList(),
        emptyList(),
        pinnedAt = pin,
    )

    @Test
    fun `restore keeps the later pin and the library lists it`() = runTest {
        val e = env()
        val (id) = e.restore.restore(listOf(entry(200)))
        e.novels.getLibrary().single().pinnedAt shouldBe 200
        e.restore.restore(listOf(entry(100)))
        e.novels.getLibrary().single().pinnedAt shouldBe 200
        e.restore.restore(listOf(entry(300)))
        e.novels.getLibrary().single().pinnedAt shouldBe 300
        e.account.titles().single { it.id == id }.pinnedAt shouldBe 300
    }

    @Test
    fun `leaving the library unpins, and only library novels are pinned`() = runTest {
        val e = env()
        val (id) = e.restore.restore(listOf(entry(0)))
        e.novels.setPinned(listOf(id), 50)
        e.novels.getLibrary().single().pinnedAt shouldBe 50

        e.novels.setFavorite(id, false, emptyList(), 0)
        e.account.title(5, "/n")!!.pinnedAt shouldBe 0
        e.novels.setPinned(listOf(id), 60)
        e.account.title(5, "/n")!!.pinnedAt shouldBe 0
    }

    @Test
    fun `the account source writes pins`() = runTest {
        val e = env()
        val (id) = e.restore.restore(listOf(entry(0)))
        e.account.setPin(id, 7)
        e.novels.getLibrary().single().pinnedAt shouldBe 7
        e.account.setPin(id, 0)
        e.novels.getLibrary().single().pinnedAt shouldBe 0
    }
}
