package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.doubles.plusOrMinus
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelDetails
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelProgress
import shiori.domain.novel.model.NovelTrack

class NovelRepositoriesTest {

    private fun list(vararg urls: String) = urls.map { NovelChapter.create(it, "Chapter $it") }

    @Test
    fun `a novel round trips and is unique per source and url`() = runTest {
        val repository = NovelRepositoryImpl(inMemoryNovelDatabase())
        val novel = Novel.create(7, "/a", "A", NovelKind.LIGHT).copy(genre = listOf("Fantasy", "Drama"), author = "Ada")

        val saved = repository.save(novel)

        saved.id shouldBe repository.getBySourceAndUrl(7, "/a")!!.id
        repository.getById(saved.id) shouldBe saved
        assertThrows<Exception> { repository.save(novel) }
    }

    @Test
    fun `networkToLocal keeps stored data but fills a missing cover`() = runTest {
        val repository = NovelRepositoryImpl(inMemoryNovelDatabase())
        val first = repository.networkToLocal(Novel.create(1, "/n", "Title"))
        val again = repository.networkToLocal(Novel.create(1, "/n", "Other").copy(coverUrl = "https://c/1.png"))

        again.id shouldBe first.id
        again.title shouldBe "Title"
        again.coverUrl shouldBe "https://c/1.png"
        repository.getById(first.id)!!.coverUrl shouldBe "https://c/1.png"
    }

    @Test
    fun `details keep stored values for null fields and mark the novel initialized`() = runTest {
        val repository = NovelRepositoryImpl(inMemoryNovelDatabase())
        val novel = repository.save(Novel.create(1, "/n", "Title").copy(author = "Ada"))

        val updated = repository.updateWithDetails(
            novel.id,
            NovelDetails(description = "d", genres = listOf("x")),
            55,
        )!!

        updated.author shouldBe "Ada"
        updated.description shouldBe "d"
        updated.genre shouldBe listOf("x")
        updated.initialized shouldBe true
        updated.lastUpdate shouldBe 55
        repository.getById(novel.id) shouldBe updated
        repository.updateWithDetails(999, NovelDetails()).shouldBeNull()
    }

    @Test
    fun `favorite stamps the date and sets categories, removing clears them`() = runTest {
        val db = inMemoryNovelDatabase()
        val repository = NovelRepositoryImpl(db)
        val categories = NovelCategoryRepositoryImpl(db)
        val novel = repository.save(Novel.create(1, "/n", "Title"))
        val category = categories.create("Reading")

        repository.setFavorite(novel.id, true, listOf(category, category), now = 100)

        repository.getById(novel.id)!!.apply {
            favorite shouldBe true
            dateAdded shouldBe 100
        }
        categories.getNovelCategoryIds(novel.id) shouldContainExactly listOf(category)

        repository.setFavorite(novel.id, false, listOf(category), now = 200)

        repository.getById(novel.id)!!.favorite shouldBe false
        categories.getNovelCategoryIds(novel.id).shouldBeEmpty()
    }

    @Test
    fun `chapter sync keeps state by url, orders by the source and drops stale chapters without state`() = runTest {
        val db = inMemoryNovelDatabase()
        val novels = NovelRepositoryImpl(db)
        val repository = NovelChapterRepositoryImpl(db)
        val novel = novels.save(Novel.create(1, "/n", "Title"))

        repository.sync(list("a", "b", "c", "d"), novel.id, now = 10) shouldBe 0
        repository.getByNovelId(novel.id).map { it.dateFetch } shouldContainExactly listOf(0L, 0, 0, 0)

        val b = repository.getByNovelId(novel.id).first { it.url == "b" }
        repository.saveProgress(b.id, NovelProgress("""{"p":1}""", 0.5), time = 20)
        val c = repository.getByNovelId(novel.id).first { it.url == "c" }
        repository.setBookmark(listOf(c.id), true)

        val added = repository.sync(list("e", "b", "c").map { it.copy(name = "N ${it.url}") }, novel.id, now = 30)

        added shouldBe 1
        val stored = repository.getByNovelId(novel.id)
        stored.map { it.url } shouldContainExactly listOf("e", "b", "c")
        stored.map { it.sourceOrder } shouldContainExactly listOf(0L, 1, 2)
        stored.first { it.url == "e" }.dateFetch shouldBe 30
        stored.first { it.url == "b" }.apply {
            name shouldBe "N b"
            locator shouldBe """{"p":1}"""
            progress shouldBe 0.5
        }
        stored.first { it.url == "c" }.bookmark shouldBe true
    }

    @Test
    fun `a dropped chapter with history is kept`() = runTest {
        val db = inMemoryNovelDatabase()
        val novels = NovelRepositoryImpl(db)
        val repository = NovelChapterRepositoryImpl(db)
        val novel = novels.save(Novel.create(1, "/n", "Title"))
        repository.sync(list("a", "b"), novel.id)
        val a = repository.getByNovelId(novel.id).first()
        repository.saveProgress(a.id, NovelProgress(null, 0.0), time = 5)

        repository.sync(list("b"), novel.id)

        repository.getByNovelId(novel.id).map { it.url }.toSet() shouldBe setOf("a", "b")
    }

    @Test
    fun `progress sets the read mark once, never clears it, and accumulates history`() = runTest {
        val db = inMemoryNovelDatabase()
        val repository = NovelChapterRepositoryImpl(db)
        val novel = NovelRepositoryImpl(db).save(Novel.create(1, "/n", "Title"))
        repository.sync(list("a"), novel.id)
        val id = repository.getByNovelId(novel.id).single().id

        repository.saveProgress(id, NovelProgress("l1", 0.4, readMs = 1000), time = 10)
        repository.saveProgress(id, NovelProgress("l2", 1.5, markRead = true, readMs = 500), time = 20)
        repository.saveProgress(id, NovelProgress("l3", 0.9, markRead = false, readMs = 250), time = 15)

        repository.getById(id)!!.apply {
            read shouldBe true
            locator shouldBe "l3"
            progress shouldBe 0.9
            lastRead shouldBe 20
        }
        repository.getHistory(novel.id).single().apply {
            lastRead shouldBe 20
            readDurationMs shouldBe 1750
        }

        repository.setRead(listOf(id), false)
        repository.getById(id)!!.apply {
            read shouldBe false
            locator.shouldBeNull()
            progress shouldBe 0.0
        }
        repository.removeHistory(novel.id)
        repository.getHistory(novel.id).shouldBeEmpty()
    }

    @Test
    fun `library counts unread, progress and new chapters, and filters by kind`() = runTest {
        val db = inMemoryNovelDatabase()
        val novels = NovelRepositoryImpl(db)
        val chapters = NovelChapterRepositoryImpl(db)
        val categories = NovelCategoryRepositoryImpl(db)
        val web = novels.save(Novel.create(1, "/w", "beta"))
        val book = novels.save(Novel.create(2, "sha256:x", "Alpha", NovelKind.BOOK))
        novels.save(Novel.create(1, "/outside", "Gamma"))
        val category = categories.create("Shelf")
        novels.setFavorite(web.id, true, listOf(category), now = 100)
        novels.setFavorite(book.id, true, now = 100)
        chapters.sync(list("a", "b"), web.id, now = 100)
        chapters.sync(list("a", "b", "c", "d"), web.id, now = 200)
        val ids = chapters.getByNovelId(web.id).associate { it.url to it.id }
        chapters.saveProgress(ids.getValue("a"), NovelProgress("x", 1.0, markRead = true), time = 150)
        chapters.saveProgress(ids.getValue("b"), NovelProgress("y", 0.5), time = 160)

        val all = novels.getLibrary()

        all.map { it.novel.title } shouldContainExactly listOf("Alpha", "beta")
        all.last().apply {
            unread shouldBe 3
            readCount shouldBe 1
            totalChapters shouldBe 4
            lastRead shouldBe 160
            latestFetch shouldBe 200
            categoryIds shouldContainExactly listOf(category)
            newChapters shouldBe 2
            progress shouldBe (1.5 / 4 plusOrMinus 1e-9)
        }
        all.first().apply {
            totalChapters shouldBe 0
            progress shouldBe 0.0
        }
        novels.getLibrary(setOf(NovelKind.BOOK)).map { it.novel.title } shouldContainExactly listOf("Alpha")
        novels.getLibrary(emptySet()).shouldBeEmpty()
    }

    @Test
    fun `categories keep their order and each has a sync uuid`() = runTest {
        val repository = NovelCategoryRepositoryImpl(inMemoryNovelDatabase())
        val a = repository.create("A")
        val b = repository.create("B")
        val c = repository.create("C")

        repository.getAll().map { it.name } shouldContainExactly listOf("A", "B", "C")

        repository.reorder(listOf(c, a, b))
        repository.rename(a, "A2")

        repository.getAll().map { it.name } shouldContainExactly listOf("C", "A2", "B")
        repository.getAll().map { it.syncUuid }.toSet().size shouldBe 3
        repository.delete(b)
        repository.getAll().map { it.id } shouldContainExactly listOf(c, a)
    }

    @Test
    fun `a track is replaced per tracker`() = runTest {
        val db = inMemoryNovelDatabase()
        val novel = NovelRepositoryImpl(db).save(Novel.create(1, "/n", "Title"))
        val repository = NovelTrackRepositoryImpl(db)
        val track = NovelTrack(0, novel.id, 2, 10, null, "T", 3.0, 100, 1, 8.0, "https://t/10", 0, 0, false)

        repository.upsert(track)
        repository.upsert(track.copy(lastChapterRead = 5.0, private = true))
        repository.upsert(track.copy(trackerId = 7702))

        repository.getByNovelId(novel.id).map { it.trackerId to it.lastChapterRead } shouldContainExactly
            listOf(2L to 5.0, 7702L to 3.0)
        repository.getByNovelId(novel.id).first().private shouldBe true
        repository.delete(novel.id, 2)
        repository.getByNovelId(novel.id).map { it.trackerId } shouldContainExactly listOf(7702L)
    }

    @Test
    fun `source repos keep their position and are unique by url`() = runTest {
        val repository = NovelSourceRepoRepositoryImpl(inMemoryNovelDatabase())
        repository.save("https://r/a.json", "A", now = 1)
        repository.save("https://r/b.json", "B", now = 2)
        repository.save("https://r/a.json", "A renamed", now = 3)

        repository.getAll().map { it.name to it.position } shouldContainExactly listOf("A renamed" to 0L, "B" to 1L)
        repository.getAll().first().addedAt shouldBe 1

        repository.reorder(listOf("https://r/b.json", "https://r/a.json"))
        repository.getAll().map { it.url } shouldContainExactly listOf("https://r/b.json", "https://r/a.json")
        repository.remove("https://r/b.json")
        repository.getAll().map { it.url } shouldContainExactly listOf("https://r/a.json")
    }

    @Test
    fun `external ids are replaced per provider and others are kept`() = runTest {
        val db = inMemoryNovelDatabase()
        val repository = NovelRepositoryImpl(db)
        val novel = repository.save(Novel.create(1, "/n", "Title"))

        repository.setExternalIds(novel.id, mapOf("anilist" to "1", "isbn" to "978"))
        repository.setExternalIds(novel.id, mapOf("anilist" to "2"))

        repository.getExternalIds(novel.id) shouldBe mapOf("anilist" to "2", "isbn" to "978")
        repository.getByFileSha256("nope").shouldBeNull()
    }

    @Test
    fun `sync triggers stamp changes with the test clock and respect suppress`() = runTest {
        val db = inMemoryNovelDatabase()
        db.novel_syncQueries.setFlags(suppress = 0, clock = 1234)
        val novels = NovelRepositoryImpl(db)
        val chapters = NovelChapterRepositoryImpl(db)
        val novel = novels.save(Novel.create(1, "/n", "Title"))
        chapters.sync(list("a"), novel.id)
        val id = chapters.getByNovelId(novel.id).single().id

        novels.setFavorite(novel.id, true, now = 5)
        chapters.setRead(listOf(id), true)

        val stamps = db.novel_syncQueries.getChanges().awaitAsList().map { (entity, key, field, updatedAt) ->
            Triple(entity, key, field) to
                updatedAt
        }
        stamps shouldContainExactly listOf(
            Triple("chapter", "1\n/n\na", "read") to 1234L,
            Triple("novel", "1\n/n", "favorite") to 1234L,
        )

        db.novel_syncQueries.setFlags(suppress = 1, clock = 1234)
        chapters.setBookmark(listOf(id), true)
        db.novel_syncQueries.getChanges().awaitAsList().size shouldBe 2
        novels.getById(novel.id).shouldNotBeNull()
    }
}
