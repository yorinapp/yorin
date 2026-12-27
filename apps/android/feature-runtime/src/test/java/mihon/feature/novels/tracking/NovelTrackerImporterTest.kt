package mihon.feature.novels.tracking

import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import mihon.feature.trackerimport.ImportKind
import mihon.feature.trackerimport.ImportOutcome
import mihon.feature.trackerimport.TrackerImportRules
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelRepository
import shiori.domain.novel.repository.NovelTrackRepository

class NovelTrackerImporterTest {

    private fun entry(id: Long, title: String, status: AnimeStatus, progress: Int, malId: Long? = null) =
        AnimeListEntry(
            remoteId = id, libraryId = 900 + id, title = title, status = status, progress = progress,
            totalEpisodes = 40, score = 8.0, startDate = 1, finishDate = 0, updatedAt = 0, private = false,
            remoteUrl = "https://tracker.example/$id", malId = malId, cover = "https://tracker.example/$id.jpg",
            format = "NOVEL",
        )

    private fun libraryNovel(novel: Novel) = LibraryNovel(novel, 0, 0, 0, 0, 0, emptyList(), 0, 0.0)

    private class Env(library: List<LibraryNovel>) {
        val novels = mockk<NovelRepository>()
        val tracks = mockk<NovelTrackRepository>()
        val categories = mockk<NovelCategoryRepository>()
        val saved = mutableListOf<Novel>()
        val upserted = mutableListOf<NovelTrack>()
        val favorites = mutableListOf<Pair<Long, List<Long>>>()

        init {
            coEvery { novels.getLibrary(any()) } returns library
            coEvery { novels.getExternalIds(any()) } returns emptyMap()
            coEvery { novels.getBySourceAndUrl(any(), any()) } returns null
            coEvery { novels.save(any()) } answers { firstArg<Novel>().copy(id = 42).also { saved += it } }
            coEvery { novels.setFavorite(any(), any(), any(), any()) } answers {
                favorites += firstArg<Long>() to thirdArg<List<Long>>()
            }
            coEvery { novels.setExternalIds(any(), any()) } returns Unit
            coEvery { tracks.getByNovelId(any()) } returns emptyList()
            coEvery { tracks.upsert(any()) } answers { upserted += firstArg<NovelTrack>() }
            coEvery { categories.getAll() } returns emptyList()
            coEvery { categories.create(any(), any()) } returns 7
        }
    }

    @Test
    fun `an unmatched novel is added as a tracker entry in its status category`() = runTest {
        val env = Env(emptyList())
        val item = TrackerImportRules.dedupe(
            ImportKind.NOVELS,
            mapOf(
                2L to listOf(entry(100, "The Quiet Tower", AnimeStatus.WATCHING, 12, malId = 555)),
                1L to listOf(entry(555, "The Quiet Tower", AnimeStatus.WATCHING, 10)),
            ),
        ).single()

        val outcome = NovelTrackerImporter(
            env.novels,
            env.tracks,
            env.categories,
        ).import(item, NovelTrackerImporter.Run(), 1234)

        outcome shouldBe ImportOutcome.ADDED
        val novel = env.saved.single()
        novel.sourceId shouldBe NovelIds.TRACKER_SOURCE_ID
        novel.url shouldBe "anilist:100"
        novel.kind shouldBe NovelKind.LIGHT
        novel.favorite shouldBe true
        novel.coverUrl shouldBe "https://tracker.example/100.jpg"
        env.favorites.single() shouldBe (42L to listOf(7L))
        coVerify { env.categories.create("Reading", any()) }
        env.upserted.map { it.trackerId } shouldContainExactly listOf(2L, 1L)
        env.upserted.first { it.trackerId == 2L }.lastChapterRead shouldBe 12.0
        env.upserted.first { it.trackerId == 1L }.remoteId shouldBe 555
        coVerify { env.novels.setExternalIds(42, mapOf("anilist" to "100", "mal" to "555")) }
    }

    @Test
    fun `a novel already in the library is only linked`() = runTest {
        val local = Novel.create(7, "/novel/tower/", "The Quiet Tower").copy(id = 3, favorite = true)
        val env = Env(listOf(libraryNovel(local)))
        val item = TrackerImportRules.dedupe(
            ImportKind.NOVELS,
            mapOf(2L to listOf(entry(100, "The Quiet Tower", AnimeStatus.COMPLETED, 40))),
        ).single()

        val outcome = NovelTrackerImporter(
            env.novels,
            env.tracks,
            env.categories,
        ).import(item, NovelTrackerImporter.Run())

        outcome shouldBe ImportOutcome.LINKED
        env.saved.size shouldBe 0
        env.upserted.single().novelId shouldBe 3
        env.upserted.single().status shouldBe AnimeStatus.COMPLETED.value
    }

    @Test
    fun `an entry imported before and not matched yet is linked, not added twice`() = runTest {
        val env = Env(emptyList())
        val before = Novel.create(NovelIds.TRACKER_SOURCE_ID, "anilist:100", "T").copy(id = 11)
        coEvery { env.novels.getBySourceAndUrl(NovelIds.TRACKER_SOURCE_ID, "anilist:100") } returns before
        val item = TrackerImportRules.dedupe(
            ImportKind.NOVELS,
            mapOf(2L to listOf(entry(100, "Entirely Different Name", AnimeStatus.WATCHING, 1))),
        ).single()

        NovelTrackerImporter(env.novels, env.tracks, env.categories)
            .import(item, NovelTrackerImporter.Run()) shouldBe ImportOutcome.LINKED
        env.saved.size shouldBe 0
    }

    @Test
    fun `a Hardcover book is added as a book entry with its url and ids`() = runTest {
        val env = Env(emptyList())
        val item = TrackerImportRules.dedupe(
            ImportKind.NOVELS,
            mapOf(7702L to listOf(entry(77, "The Lantern Year", AnimeStatus.COMPLETED, 0))),
        ).single()

        NovelTrackerImporter(env.novels, env.tracks, env.categories)
            .import(item, NovelTrackerImporter.Run(), 1234) shouldBe ImportOutcome.ADDED
        val novel = env.saved.single()
        novel.url shouldBe "hardcover:77"
        novel.kind shouldBe NovelKind.BOOK
        novel.sourceId shouldBe NovelIds.TRACKER_SOURCE_ID
        env.upserted.single().trackerId shouldBe 7702L
        coVerify { env.novels.setExternalIds(42, mapOf("hardcover" to "77")) }
    }
}
