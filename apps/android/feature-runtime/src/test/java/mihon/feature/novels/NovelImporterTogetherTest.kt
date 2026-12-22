package mihon.feature.novels

import android.content.Context
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository
import java.io.File

/**
 * `page-states.json` "together": downloading a listed file of a web novel makes a separate book entry from the
 * detected bytes; the web novel is not touched.
 */
class NovelImporterTogetherTest {

    private val epub = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/epub/epub3-nav.epub") }
        .first { it.isFile }

    private class Store : NovelRepository by mockk() {
        val rows = mutableMapOf<Long, Novel>()
        var next = 100L
        fun add(novel: Novel): Novel = novel.copy(id = next++).also { rows[it.id] = it }
        override suspend fun getById(id: Long) = rows[id]
        override suspend fun getBySourceAndUrl(sourceId: Long, url: String) =
            rows.values.firstOrNull { it.sourceId == sourceId && it.url == url }
        override suspend fun getByFileSha256(sha256: String) = rows.values.firstOrNull { it.fileSha256 == sha256 }
        override suspend fun networkToLocal(novel: Novel) = add(novel)
        override suspend fun save(novel: Novel): Novel = novel.also { rows[it.id] = it }
        override suspend fun setFavorite(id: Long, favorite: Boolean, categoryIds: List<Long>, now: Long) {
            rows[id] = rows.getValue(id).copy(favorite = favorite)
        }
    }

    @Test
    fun `a downloaded file is its own book entry and the web novel stays as it was`(@TempDir dir: File) = runTest {
        val context = mockk<Context>()
        every { context.filesDir } returns dir
        val files = NovelFiles(context)
        val store = Store()
        val chapters = mockk<NovelChapterRepository>()
        coEvery { chapters.sync(any<List<NovelChapter>>(), any(), any()) } returns 0
        val importer = NovelImporter(context, files, NovelBookCache(files), store, chapters)

        val sourceId = 77L
        val web = store.add(
            Novel.create(sourceId, "novel/short-tale", "Short Tale", NovelKind.WEB).copy(favorite = true),
        )
        val before = store.rows.getValue(web.id)

        suspend fun download(hint: String) = importer.import(
            epub.copyTo(File(dir, "download.part"), overwrite = true),
            BookOrigin(
                sourceId = sourceId,
                url = NovelBookFiles.identity(web.url, "https://novels.example/files/1"),
                format = hint,
                preferFile = true,
            ),
            fallbackTitle = web.title,
        )

        // The plugin's hint says pdf; the bytes are an EPUB
        val first = download("pdf")
        first.isNew shouldBe true
        first.novelId shouldNotBe web.id
        val book = store.rows.getValue(first.novelId)
        book.url shouldBe "novel/short-tale#file:https://novels.example/files/1"
        book.filePath!!.endsWith(".epub") shouldBe true
        NovelPageState.of(book, hasBookFiles = false, chapterCount = 9, fileMissing = false).let {
            it.entry shouldBe NovelPageState.Entry.BOOK
            it.primary shouldBe NovelPageState.Primary.OPEN_EPUB
            it.badge shouldBe "EPUB"
        }

        // The web novel keeps its id, url, format and library state, and still offers chapters
        store.rows.getValue(web.id) shouldBe before
        NovelPageState.of(before, hasBookFiles = true, chapterCount = 12, fileMissing = false).let {
            it.entry shouldBe NovelPageState.Entry.WEB
            it.primary shouldBe NovelPageState.Primary.READ_CHAPTERS
            it.badge shouldBe null
        }

        // The same file again replaces only the book entry's file
        val again = download("epub")
        again.novelId shouldBe first.novelId
        again.isNew shouldBe false
        store.rows.getValue(web.id) shouldBe before
        store.rows.size shouldBe 2
    }
}
