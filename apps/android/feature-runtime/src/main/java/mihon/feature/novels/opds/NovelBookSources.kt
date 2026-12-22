package mihon.feature.novels.opds

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.novels.BookOrigin
import mihon.feature.novels.NovelFiles
import mihon.feature.novels.NovelImporter
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.repository.NovelRepository
import java.io.File

/** A book in a list or a sheet, whatever catalog it comes from. */
data class BookCard(
    val key: String,
    val title: String,
    val authors: List<String>,
    val summary: String? = null,
    val language: String? = null,
    val cover: String? = null,
    /** "EPUB" or "PDF", empty while a Project Gutenberg book's page has not been read. */
    val format: OpdsBookFormat? = null,
    val publication: OpdsPublication? = null,
)

/**
 * What the book catalogs do: browsing OPDS servers and Project Gutenberg, and putting a book into the library (one file
 * downloaded into `novels/books`, then imported under the catalog's source and the entry's id).
 */
@Inject
@SingleIn(AppScope::class)
class NovelBookSources(
    private val client: OpdsClient,
    private val servers: OpdsServers,
    private val importer: NovelImporter,
    private val files: NovelFiles,
    private val novels: NovelRepository,
) {
    private val pacer = RequestPacer()
    private val pages = object : LinkedHashMap<String, OpdsFeed>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, OpdsFeed>?) = size > MAX_PAGES
    }

    // OPDS servers

    suspend fun serverFeed(server: OpdsServerRecord, url: String): OpdsFeed =
        client.feed(url, servers.access(server))

    suspend fun serverSearch(server: OpdsServerRecord, feed: OpdsFeed, terms: String): String? {
        val template = client.searchTemplate(feed, servers.access(server)) ?: return null
        return Opds.expandTemplate(template, terms)
    }

    /** A cover of a server that wants a login (the server's own origin only). */
    suspend fun serverImage(
        server: OpdsServerRecord,
        url: String,
    ): ByteArray = client.image(url, servers.access(server))

    suspend fun addFromServer(server: OpdsServerRecord, publication: OpdsPublication): NovelImporter.Imported {
        val (acquisition, format) = Opds.pickAcquisition(publication.acquisitions)
            ?: throw OpdsException.Invalid("this book comes in no format that can be read here")
        val access = servers.access(server)
        val cover = if (format == OpdsBookFormat.PDF) {
            (publication.cover ?: publication.thumbnail)?.let { runCatching { client.image(it, access) }.getOrNull() }
        } else {
            null
        }
        val origin = BookOrigin(
            sourceId = server.sourceId,
            url = publication.key,
            title = publication.title,
            author = publication.authors.joinToString(", ").ifEmpty { null },
            description = publication.summary,
            coverUrl = publication.cover ?: publication.thumbnail,
            cover = cover,
        )
        return downloadAndImport(acquisition.href, access, null, origin, publication.title, paced = false)
    }

    // Project Gutenberg

    /** A catalog page of the site, paced, and kept for the session so going back asks nothing again. */
    suspend fun gutenbergFeed(url: String): OpdsFeed {
        synchronized(pages) { pages[url] }?.let { return it }
        if (!Gutenberg.isSiteUrl(url)) throw OpdsException.Invalid("that page is not on gutenberg.org")
        val feed = pacer.run { client.feed(url, null, Gutenberg.USER_AGENT) }
        synchronized(pages) { pages[url] = feed }
        return feed
    }

    suspend fun gutenbergBook(number: Long): OpdsPublication =
        gutenbergFeed(Gutenberg.detailUrl(number)).publications.firstOrNull()
            ?: throw OpdsException.NotFound(Gutenberg.HOST)

    suspend fun addGutenberg(number: Long): NovelImporter.Imported {
        val book = gutenbergBook(number)
        val (acquisition, _) = Opds.pickAcquisition(book.acquisitions)
            ?: throw OpdsException.Invalid("this book has no EPUB to download")
        if (!Gutenberg.isSiteUrl(acquisition.href)) throw OpdsException.Invalid("the download is not on gutenberg.org")
        val origin = BookOrigin(
            sourceId = NovelIds.GUTENBERG_SOURCE_ID,
            url = number.toString(),
            title = book.title,
            author = book.authors.joinToString(", ") { Gutenberg.displayName(it) }.ifEmpty { null },
            description = book.summary?.let(Gutenberg::summaryOf),
            coverUrl = Gutenberg.coverUrl(number),
        )
        // The page came first, and the pacer waits the gap again before the file.
        return downloadAndImport(acquisition.href, null, Gutenberg.USER_AGENT, origin, book.title, paced = true)
    }

    // The library

    /** The library entry of a catalog book: its novel when it is in the library with its file on this device. */
    suspend fun inLibrary(sourceId: Long, url: String): Novel? =
        novels.getBySourceAndUrl(sourceId, url)?.takeIf { it.favorite && files.bookFile(it) != null }

    private suspend fun downloadAndImport(
        href: String,
        access: OpdsAccess?,
        userAgent: String?,
        origin: BookOrigin,
        title: String,
        paced: Boolean,
    ): NovelImporter.Imported {
        val temp = withContext(Dispatchers.IO) {
            files.books.mkdirs()
            File.createTempFile("catalog", ".part", files.books)
        }
        try {
            if (paced) {
                pacer.run { client.download(href, access, temp, userAgent) }
            } else {
                client.download(href, access, temp, userAgent)
            }
            return importer.import(temp, origin, title)
        } finally {
            withContext(Dispatchers.IO) { temp.delete() }
        }
    }

    private companion object {
        const val MAX_PAGES = 40
    }
}
