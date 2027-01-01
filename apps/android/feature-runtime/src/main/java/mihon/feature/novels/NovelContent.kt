package mihon.feature.novels

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.novels.runtime.NovelSourceManager
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.repository.NovelChapterRepository

/** One chapter ready for the reader: [baseUrl] is what relative links and images in [html] resolve against. */
data class NovelChapterContent(val html: String, val baseUrl: String, val words: Int, val css: String? = null)

class NovelContentException(message: String) : Exception(message)

/** Where a chapter's HTML comes from: an EPUB's spine item, the downloaded file, else the plugin. */
@Inject
@SingleIn(AppScope::class)
class NovelContent(
    private val manager: NovelSourceManager,
    private val chapters: NovelChapterRepository,
    private val files: NovelFiles,
    private val books: NovelBookCache,
) {

    /** The plugin's effective site ([NovelEffectiveSite]), for resolving links; blank for local books. */
    fun siteOf(novel: Novel): String {
        val declared = manager.installed().valid.firstOrNull { it.sourceId == novel.sourceId }?.site ?: return ""
        return NovelEffectiveSite.of(
            declared,
            listOf(novel.url, novel.coverUrl),
            manager.requestedHosts(novel.sourceId),
        )
    }

    suspend fun load(novel: Novel, chapter: NovelChapter): NovelChapterContent {
        if (NovelIds.isBookEntry(novel)) {
            val book = books.book(novel) ?: throw NovelContentException(BOOK_MISSING)
            val bytes = withContext(Dispatchers.IO) { book.read(chapter.url) } ?: throw NovelContentException(MISSING)
            val html = String(bytes, Charsets.UTF_8)
            return NovelChapterContent(
                html,
                NovelWebHost.bookUrl(novel.id, chapter.url),
                NovelReadingMath.wordCount(html),
                withContext(Dispatchers.IO) { NovelEpubCss.collect(html, chapter.url, book::read) },
            )
        }
        val base = siteOf(novel).ifBlank { "about:blank" }
        val file = files.downloadFile(novel.id, chapter.id)
        val saved = withContext(Dispatchers.IO) { file.takeIf { it.isFile }?.readText() }
        val html = saved ?: fetch(novel, chapter)
        return NovelChapterContent(html, base, NovelReadingMath.wordCount(html))
    }

    suspend fun fetch(novel: Novel, chapter: NovelChapter): String =
        manager.plugin(novel.sourceId).parseChapter(chapter.url)

    /** Saves a chapter for offline reading and flags it. */
    suspend fun download(novel: Novel, chapter: NovelChapter) {
        if (NovelIds.isBookEntry(novel)) return
        val html = fetch(novel, chapter)
        withContext(Dispatchers.IO) {
            val file = files.downloadFile(novel.id, chapter.id)
            file.parentFile?.mkdirs()
            file.writeText(html)
        }
        chapters.setDownloaded(listOf(chapter.id), true)
    }

    suspend fun removeDownload(novelId: Long, chapterId: Long) {
        withContext(Dispatchers.IO) { files.downloadFile(novelId, chapterId).delete() }
        chapters.setDownloaded(listOf(chapterId), false)
    }

    companion object {
        const val MISSING = "This chapter is missing."
        const val BOOK_MISSING = "The book's file is not on this device. Import the EPUB again to read it."
    }
}
