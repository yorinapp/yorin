package shiori.data.novel

import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelProgress
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.model.RestoredNovel
import shiori.domain.novel.model.RestoredNovelHistory

/** The restore rules of `docs/media-backup-format.md`, "Restore rules (novels)". */
class NovelRestoreRepositoryTest {

    private class Env(db: NovelDatabase) {
        val novels = NovelRepositoryImpl(db)
        val chapters = NovelChapterRepositoryImpl(db)
        val tracks = NovelTrackRepositoryImpl(db)
        val restore = NovelRestoreRepositoryImpl(db, novels, tracks, NovelAnnotationRepositoryImpl(db))
    }

    private suspend fun env() = Env(inMemoryNovelDatabase())

    private fun entry(
        novel: Novel = Novel.create(5, "/n", "Backup title").copy(favorite = true, dateAdded = 100, viewerFlags = 3),
        chapters: List<NovelChapter> = emptyList(),
        history: List<RestoredNovelHistory> = emptyList(),
        tracks: List<NovelTrack> = emptyList(),
    ) = RestoredNovel(novel, mapOf("anilist" to "1"), chapters, emptyList(), history, tracks)

    private fun chapter(
        url: String,
        read: Boolean = false,
        locator: String? = null,
        progress: Double = 0.0,
        lastRead: Long = 0,
    ) =
        NovelChapter.create(
            url,
            "C $url",
        ).copy(read = read, locator = locator, progress = progress, lastRead = lastRead)

    @Test
    fun `a new novel is inserted with its chapters, history and track`() = runTest {
        val env = env()
        val ids = env.restore.restore(
            listOf(
                entry(
                    chapters = listOf(
                        chapter("/1", read = true),
                        chapter("/2", locator = "{}", progress = 0.5, lastRead = 9),
                    ),
                    history = listOf(RestoredNovelHistory("/2", 9, 1000)),
                    tracks = listOf(NovelTrack(-1, -1, 2, 77, null, "T", 1.0, 5, 1, 8.0, "u", 0, 0, false)),
                ),
            ),
            now = 50,
        )

        val novel = env.novels.getById(ids.single())!!
        novel.favorite shouldBe true
        novel.dateAdded shouldBe 100
        novel.viewerFlags shouldBe 3
        val chapters = env.chapters.getByNovelId(novel.id)
        chapters.map { it.url } shouldContainExactly listOf("/1", "/2")
        chapters.map { it.dateFetch } shouldContainExactly listOf(50L, 50L)
        env.chapters.getHistory(novel.id).single().readDurationMs shouldBe 1000
        env.tracks.getByNovelId(novel.id).single().remoteId shouldBe 77
        env.novels.getExternalIds(novel.id) shouldBe mapOf("anilist" to "1")
    }

    @Test
    fun `restoring over a local novel ORs flags and takes the later locator`() = runTest {
        val env = env()
        val local = env.novels.save(Novel.create(5, "/n", "Local").copy(initialized = true, favorite = false))
        env.chapters.sync(listOf(NovelChapter.create("/1", "One"), NovelChapter.create("/2", "Two")), local.id, 1)
        val c = env.chapters.getByNovelId(local.id)
        env.chapters.saveProgress(c[0].id, NovelProgress("{\"l\":1}", 0.2), 10)
        env.chapters.saveProgress(c[1].id, NovelProgress("{\"l\":2}", 0.2), 100)
        env.chapters.setBookmark(listOf(c[0].id), true)

        env.restore.restore(
            listOf(
                entry(
                    chapters = listOf(
                        chapter("/1", read = true, locator = "{\"b\":1}", progress = 0.9, lastRead = 20),
                        chapter("/2", locator = "{\"b\":2}", progress = 0.9, lastRead = 100),
                    ),
                    history = listOf(RestoredNovelHistory("/1", 5, 10)),
                ),
            ),
        )

        val novel = env.novels.getBySourceAndUrl(5, "/n")!!
        novel.title shouldBe "Local"
        novel.favorite shouldBe true
        val after = env.chapters.getByNovelId(local.id)
        after[0].read shouldBe true
        after[0].bookmark shouldBe true
        after[0].locator shouldBe "{\"b\":1}"
        after[0].progress shouldBe 0.9
        // A tie keeps the local locator
        after[1].locator shouldBe "{\"l\":2}"
        after[1].progress shouldBe 0.2
    }

    @Test
    fun `history keeps the latest time and the longest read time`() = runTest {
        val env = env()
        val first = RestoredNovelHistory("/1", 50, 500)
        env.restore.restore(listOf(entry(chapters = listOf(chapter("/1")), history = listOf(first))))
        env.restore.restore(
            listOf(entry(chapters = listOf(chapter("/1")), history = listOf(RestoredNovelHistory("/1", 20, 900)))),
        )

        val novel = env.novels.getBySourceAndUrl(5, "/n")!!
        val history = env.chapters.getHistory(novel.id).single()
        history.lastRead shouldBe 50
        history.readDurationMs shouldBe 900
    }

    @Test
    fun `a book restores with its file hash from the url`() = runTest {
        val env = env()
        val book = Novel.create(9, "sha256:abc123", "A Short Book", NovelKind.BOOK).copy(favorite = true)

        env.restore.restore(listOf(entry(novel = book)))

        env.novels.getByFileSha256("abc123")!!.title shouldBe "A Short Book"
    }
}
