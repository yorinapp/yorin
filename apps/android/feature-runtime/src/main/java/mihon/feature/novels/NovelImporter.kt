package mihon.feature.novels

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.core.archive.EpubBook
import mihon.feature.novels.runtime.NovelBookDetector
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository
import java.io.File
import java.security.MessageDigest

/**
 * Where a book came from when it is not a plain local file: an OPDS server's or Project Gutenberg's entry. The novel
 * gets this source and url (the entry's Atom `id`, or the ebook number) instead of the local source and the hash, and
 * the listing's title, author and summary; the file hash is kept in `file_sha256` all the same.
 */
class BookOrigin(
    val sourceId: Long,
    val url: String,
    val title: String? = null,
    val author: String? = null,
    val description: String? = null,
    val coverUrl: String? = null,
    /** The listing's cover, kept when the file has none of its own (a PDF, or an EPUB without one). */
    val cover: ByteArray? = null,
    /**
     * A plugin's book file: the file's own title and author win over [title] and [author] (the plugin novel's, a
     * fallback), and the entry is found by source and url only, never by another entry's file hash.
     */
    val preferFile: Boolean = false,
    /** The detected format of a plugin's file; one that is not an EPUB or a PDF is a book entry without chapters. */
    val format: String? = null,
)

/**
 * Imports an EPUB or a PDF into the library: the file is copied to `novels/books/<sha256>.<epub|pdf>`, a `book` entry
 * of the local source is made from its metadata, and its chapters are the spine items (a PDF has one). The entry's url
 * is `sha256:<hex>`, so importing the same file again finds the same entry (also a restored one) and only restores its
 * file. A file that came from a catalog ([BookOrigin]) is stored under the catalog's source and entry instead.
 */
@Inject
@SingleIn(AppScope::class)
class NovelImporter(
    private val context: Context,
    private val files: NovelFiles,
    private val books: NovelBookCache,
    private val novels: NovelRepository,
    private val chapters: NovelChapterRepository,
) {

    class Imported(val novelId: Long, val isNew: Boolean, val title: String)

    class Unreadable(cause: Throwable? = null) : Exception("The file could not be read.", cause)

    suspend fun import(uri: Uri): Imported = withContext(Dispatchers.IO) {
        files.books.mkdirs()
        val temp = File.createTempFile("import", ".part", files.books)
        try {
            val sha = copyAndHash(uri, temp)
            store(temp, sha, fallbackTitle(uri), null)
        } finally {
            temp.delete()
        }
    }

    /** A downloaded [file] from a catalog; it is copied into the books folder and can be deleted afterwards. */
    suspend fun import(file: File, origin: BookOrigin, fallbackTitle: String): Imported = withContext(Dispatchers.IO) {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        store(file, digest.digest().joinToString("") { "%02x".format(it) }, fallbackTitle, origin)
    }

    private fun isPdf(file: File): Boolean = file.inputStream().use { input ->
        val head = ByteArray(5)
        input.read(head) == 5 && String(head, Charsets.ISO_8859_1) == "%PDF-"
    }

    private suspend fun store(temp: File, sha: String, fallbackTitle: String, origin: BookOrigin?): Imported {
        // The bytes decide, never a plugin's hint: a "pdf" hint over an EPUB's bytes is an EPUB
        val detected = if (origin == null) {
            null
        } else {
            (NovelBookDetector.detect(temp) as? NovelBookDetector.Result.Format)?.format ?: origin.format
        }
        val other = detected?.takeIf { it !in NovelBookDetector.READABLE }
        val pdf = other == null && (detected == "pdf" || isPdf(temp))
        val book = if (pdf || other != null) {
            null
        } else {
            try {
                EpubBook.open(temp)
            } catch (e: Exception) {
                throw Unreadable(e)
            }
        }
        try {
            return store(temp, sha, other ?: if (pdf) "pdf" else "epub", book, fallbackTitle, origin)
        } finally {
            book?.close()
        }
    }

    private suspend fun store(
        temp: File,
        sha: String,
        extension: String,
        book: EpubBook?,
        fallbackTitle: String,
        origin: BookOrigin?,
    ): Imported {
        val pdf = extension == "pdf"
        val destination = files.bookFile(sha, extension)
        if (!destination.exists()) {
            // Copied beside it first, so a partial file never sits under the final name
            val partial = File(destination.parentFile, destination.name + ".part")
            temp.copyTo(partial, overwrite = true)
            if (!partial.renameTo(destination)) {
                partial.delete()
                throw Unreadable()
            }
        }
        files.covers.mkdirs()
        val epubCover = book?.cover?.let { href -> book.read(href) }
        val cover = epubCover ?: origin?.cover ?: if (pdf) PdfBook.firstPage(destination) else null
        cover?.let { bytes -> runCatching { files.coverFile(sha).writeBytes(bytes) } }

        val sourceId = origin?.sourceId ?: NovelIds.LOCAL_SOURCE_ID
        val url = origin?.url ?: NovelIds.localBookUrl(sha)
        val fileTitle = book?.metadata?.title?.trim()?.takeIf { it.isNotEmpty() }
        val originTitle = origin?.title?.trim()?.takeIf { it.isNotEmpty() }
        val title = (if (origin?.preferFile == true) fileTitle ?: originTitle else originTitle ?: fileTitle)
            ?: fallbackTitle
        val author = if (origin?.preferFile == true) {
            book?.metadata?.author?.takeIf { it.isNotBlank() } ?: origin.author
        } else {
            origin?.author ?: book?.metadata?.author
        }
        val byUrl = novels.getBySourceAndUrl(sourceId, url)
        val stored = byUrl ?: if (origin?.preferFile == true) null else novels.getByFileSha256(sha)
        val oldSha = byUrl?.fileSha256.takeIf { origin?.preferFile == true }
        val isNew = stored == null
        var record = stored ?: novels.networkToLocal(
            Novel.create(sourceId, url, title, NovelKind.BOOK).copy(
                author = author,
                description = origin?.description,
                coverUrl = origin?.coverUrl,
                status = 2,
            ),
        )
        record = novels.save(
            record.copy(
                filePath = "books/$sha.$extension",
                fileSha256 = sha,
                initialized = true,
                lastUpdate = if (record.lastUpdate == 0L) System.currentTimeMillis() else record.lastUpdate,
            ),
        )
        books.forget(record.id)
        if (oldSha != null && oldSha != sha && novels.getByFileSha256(oldSha) == null) {
            // The replaced file of a re-downloaded plugin book
            files.bookFiles(oldSha).forEach { it.delete() }
            files.coverFile(oldSha).delete()
        }

        val rows = if (book == null && extension != "pdf") {
            emptyList()
        } else if (book == null) {
            listOf(NovelChapter.create(PDF_CHAPTER_URL, title, 1.0, -1.0))
        } else {
            // Parts or volumes (level-1 TOC entries over chapters) become volumes 1, 2, ... in order.
            val parts = book.chapters.mapNotNull { it.volume }.distinct()
            book.chapters.map { chapter ->
                val volume = chapter.volume?.let { parts.indexOf(it) + 1 }?.takeIf { parts.size >= 2 && it > 0 }
                NovelChapter.create(chapter.href, chapter.name, chapter.number.toDouble(), volume?.toDouble() ?: -1.0)
            }
        }
        chapters.sync(rows, record.id)
        // A removed book comes back into the library; one that is in it stays where it is.
        if (isNew || !record.favorite) novels.setFavorite(record.id, true)
        return Imported(record.id, isNew, record.title)
    }

    private fun copyAndHash(uri: Uri, target: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val input = context.contentResolver.openInputStream(uri) ?: throw Unreadable()
        input.use { source ->
            target.outputStream().use { out ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val read = source.read(buffer)
                    if (read < 0) break
                    digest.update(buffer, 0, read)
                    out.write(buffer, 0, read)
                }
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun fallbackTitle(uri: Uri): String {
        val name = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
        return (name ?: uri.lastPathSegment ?: "Book").substringBeforeLast('.')
    }

    companion object {
        /** The one chapter of a PDF (an EPUB's chapter url is its spine item's zip path). */
        const val PDF_CHAPTER_URL = "book.pdf"
    }
}
