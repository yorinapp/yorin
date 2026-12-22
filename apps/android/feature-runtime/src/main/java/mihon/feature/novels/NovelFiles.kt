package mihon.feature.novels

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import mihon.core.archive.EpubBook
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/** Where Novels keeps its files: `filesDir/novels/{books,downloads,covers}`. */
@Inject
@SingleIn(AppScope::class)
class NovelFiles(context: Context) {
    val root = File(context.filesDir, "novels")
    val books = File(root, "books")
    val downloads = File(root, "downloads")
    val covers = File(root, "covers")

    fun bookFile(sha256: String, extension: String = "epub") = File(books, "$sha256.$extension")

    fun coverFile(sha256: String) = File(covers, "$sha256.img")

    fun downloadFile(novelId: Long, chapterId: Long) = File(downloads, "$novelId/$chapterId.html")

    fun downloadFolder(novelId: Long) = File(downloads, novelId.toString())

    /** Every stored file of [sha256], whatever its extension. */
    fun bookFiles(sha256: String): List<File> =
        books.listFiles { file -> file.name.startsWith("$sha256.") && !file.name.endsWith(".part") }.orEmpty().toList()

    /** The imported file of a book, when it is on this device. */
    fun bookFile(novel: Novel): File? {
        val sha = novel.fileSha256 ?: novel.url.removePrefix("sha256:").takeIf { novel.url.startsWith("sha256:") }
        return sha?.let(::bookFiles)?.firstOrNull { it.isFile }
    }

    /** The format a book was stored as (the file's extension), `epub` when it is not on this device. */
    fun format(novel: Novel): String = novel.filePath?.substringAfterLast('/')?.substringAfter('.', "")
        ?.takeIf { it.isNotEmpty() } ?: bookFile(novel)?.name?.substringAfter('.', "")?.takeIf { it.isNotEmpty() }
        ?: "epub"

    /** A PDF book is read by the PDF viewer; every other book is an EPUB. */
    fun isPdf(novel: Novel): Boolean = bookFile(novel)?.extension.equals("pdf", ignoreCase = true) ||
        novel.filePath?.endsWith(".pdf", ignoreCase = true) == true

    /** What the list shows as cover: the book's own file, else the source's url. */
    fun cover(novel: Novel): Any? = novel.fileSha256?.let(::coverFile)?.takeIf { it.isFile }
        ?: if (NovelIds.hasPlugin(novel) || novel.url.contains("#file:")) {
            // A plugin site's image goes through the network guard
            NovelPluginImage.of(novel.coverUrl)
        } else {
            novel.coverUrl
        }

    fun hasDownloads(novelId: Long) = downloadFolder(novelId).list()?.isNotEmpty() == true
}

/** Parsed EPUBs by novel id, so page turns and the web view's resource requests open each book once. */
@Inject
@SingleIn(AppScope::class)
class NovelBookCache(private val files: NovelFiles) {
    private val books = ConcurrentHashMap<Long, EpubBook>()

    fun book(novel: Novel): EpubBook? {
        books[novel.id]?.let { return it }
        val file = files.bookFile(novel) ?: return null
        val book = runCatching { EpubBook.open(file) }.getOrNull() ?: return null
        return books.putIfAbsent(novel.id, book) ?: book
    }

    fun forget(novelId: Long) {
        books.remove(novelId)?.close()
    }
}
