package shiori.data.media

import app.cash.sqldelight.async.coroutines.awaitAsList
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import shiori.domain.media.model.Media
import shiori.domain.media.model.RestoredMedia

/** Pins and category sections in the media database (`contracts/fixtures/library/README.md`). */
class MediaPinTest {

    private class Env(val db: MediaDatabase) {
        val media = MediaRepositoryImpl(db)
        val categories = MediaCategoryRepositoryImpl(db)
        val restore = MediaRestoreRepositoryImpl(
            db,
            media,
            MediaEpisodeRepositoryImpl(db),
            categories,
            MediaTrackRepositoryImpl(db),
        )
        val account = AccountMediaSource(db)
    }

    private suspend fun env() = Env(inMemoryMediaDatabase())

    private suspend fun Env.add(url: String, favorite: Boolean = true): Long =
        media.insert(Media.create(1, url, url).copy(favorite = favorite, dateAdded = 1))

    @Test
    fun `pins only titles in the library, and leaving it unpins`() = runTest {
        val e = env()
        val a = e.add("/a")
        val b = e.add("/b", favorite = false)

        e.media.setPinned(listOf(a, b), 1_700_000_000_000)
        e.media.getPins() shouldBe mapOf(a to 1_700_000_000_000)

        e.media.update(e.media.getById(a)!!.copy(favorite = false))
        e.media.getPins() shouldBe emptyMap()
        e.db.media_pinQueries.getPin(a).awaitAsList() shouldBe emptyList()
    }

    @Test
    fun `unpinning and deleting clear the pin`() = runTest {
        val e = env()
        val a = e.add("/a")
        val b = e.add("/b")
        e.media.setPinned(listOf(a, b), 5)

        e.media.setPinned(listOf(a), 0)
        e.media.delete(b)

        e.db.media_pinQueries.getPins().awaitAsList() shouldBe emptyList()
    }

    @Test
    fun `restore keeps the later pin`() = runTest {
        val e = env()
        fun entry(pin: Long) = RestoredMedia(
            Media.create(1, "/a", "A").copy(favorite = true, dateAdded = 1),
            emptyList(),
            emptyList(),
            emptyList(),
            emptyList(),
            emptyList(),
            pinnedAt = pin,
        )

        val (id) = e.restore.restore(listOf(entry(200)))
        e.media.getPins() shouldBe mapOf(id to 200L)
        e.restore.restore(listOf(entry(100)))
        e.media.getPins() shouldBe mapOf(id to 200L)
        e.restore.restore(listOf(entry(300)))
        e.media.getPins() shouldBe mapOf(id to 300L)
        e.restore.restore(listOf(entry(0)))
        e.media.getPins() shouldBe mapOf(id to 300L)
    }

    @Test
    fun `categories keep their section, and unknown values are shared`() = runTest {
        val e = env()
        val anime = e.categories.insert("Seasonal", 0, "anime")
        val shared = e.categories.insert("Favourites", 0, null)
        val odd = e.categories.insert("Odd", 0, "books")

        e.categories.getAll().associate { it.id to it.section } shouldBe
            mapOf(anime to "anime", shared to null, odd to null)

        e.categories.setSection(shared, "movies")
        e.categories.setSection(anime, null)
        e.categories.getAll().associate { it.id to it.section } shouldBe
            mapOf(anime to null, shared to "movies", odd to null)
        e.account.categories().associate { it.id to it.section } shouldBe
            mapOf(anime to null, shared to "movies", odd to null)
    }

    @Test
    fun `the account source reads and writes pins`() = runTest {
        val e = env()
        val a = e.add("/a")
        e.account.setPin(a, 42)
        e.account.titles().single().pinnedAt shouldBe 42
        e.account.title(1, "/a")!!.pinnedAt shouldBe 42
        e.account.setPin(a, 0)
        e.account.titles().single().pinnedAt shouldBe 0
    }
}
