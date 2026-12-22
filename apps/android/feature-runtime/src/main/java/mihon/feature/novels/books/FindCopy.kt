package mihon.feature.novels.books

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import mihon.feature.novels.NovelSync
import mihon.feature.novels.opds.Gutenberg
import mihon.feature.novels.opds.NovelBookSources
import mihon.feature.novels.opds.Opds
import mihon.feature.novels.opds.OpdsBookFormat
import mihon.feature.novels.opds.OpdsException
import mihon.feature.novels.opds.OpdsPublication
import mihon.feature.novels.opds.OpdsServers
import mihon.feature.novels.runtime.NovelItem
import mihon.feature.novels.runtime.NovelSourceManager
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.repository.NovelRepository

/** Where a copy can be looked for. */
data class CopyPlace(val kind: Kind, val sourceId: Long, val name: String) {
    enum class Kind { GUTENBERG, OPDS, PLUGIN }
}

/** One result of a place that is the book looked for. */
data class BookCopy(
    val place: CopyPlace,
    /** Gutenberg: the ebook number; OPDS: the entry key; plugin: the novel's path. */
    val id: String,
    val title: String,
    val authors: List<String>,
    val cover: String?,
    val formats: List<OpdsBookFormat>,
    val canAdd: Boolean,
    /** The library entry, when the copy is in the library already. */
    val novelId: Long?,
    internal val publication: OpdsPublication? = null,
    internal val item: NovelItem? = null,
) {
    val key: String get() = "${place.kind}:${place.sourceId}:$id"
}

/**
 * "Find a copy" of a catalogue book: Project Gutenberg, each OPDS server and each installed plugin are asked one place
 * at a time (so the sheet fills in as they answer), results are matched with [BookCatalogs.isCopy], and a copy is added
 * with that place's own add, then the book's ids are saved on the novel.
 */
@Inject
@SingleIn(AppScope::class)
class FindCopy(
    private val sources: NovelBookSources,
    private val servers: OpdsServers,
    private val manager: NovelSourceManager,
    private val sync: NovelSync,
    private val novels: NovelRepository,
) {

    /** Project Gutenberg, every OPDS server and every installed plugin, in that order. */
    fun places(): List<CopyPlace> = buildList {
        add(CopyPlace(CopyPlace.Kind.GUTENBERG, NovelIds.GUTENBERG_SOURCE_ID, "Project Gutenberg"))
        servers.servers.value.forEach { add(CopyPlace(CopyPlace.Kind.OPDS, it.sourceId, it.name)) }
        manager.installed().valid.forEach { add(CopyPlace(CopyPlace.Kind.PLUGIN, it.sourceId, it.name)) }
    }

    /** The site of the plugin behind [place]: where a check without an address of its own is passed. */
    fun site(place: CopyPlace): String? =
        manager.installed().valid.firstOrNull { it.sourceId == place.sourceId }?.site?.takeIf { it.isNotBlank() }

    /** Tells the plugin of [place] that a check on [host] was passed in the web view (its User-Agent goes along). */
    suspend fun checkPassed(place: CopyPlace, host: String, userAgent: String?) {
        if (place.kind != CopyPlace.Kind.PLUGIN) return
        runCatching { manager.plugin(place.sourceId).challengePassed(host, userAgent) }
    }

    suspend fun find(place: CopyPlace, book: CatalogBook): List<BookCopy> = when (place.kind) {
        CopyPlace.Kind.GUTENBERG -> findGutenberg(place, book)
        CopyPlace.Kind.OPDS -> findOpds(place, book)
        CopyPlace.Kind.PLUGIN -> findPlugin(place, book)
    }

    private suspend fun findGutenberg(place: CopyPlace, book: CatalogBook): List<BookCopy> {
        val feed = sources.gutenbergFeed(Gutenberg.searchUrl(BookCatalogs.copyQuery(book, withAuthor = true)))
        return Gutenberg.entries(feed)
            .filter { BookCatalogs.isCopy(book, it.title, listOfNotNull(it.author)) }
            .map {
                BookCopy(
                    place = place,
                    id = it.number.toString(),
                    title = it.title,
                    authors = listOfNotNull(it.author),
                    cover = Gutenberg.thumbnailUrl(it.number),
                    formats = emptyList(),
                    canAdd = true,
                    novelId = sources.inLibrary(NovelIds.GUTENBERG_SOURCE_ID, it.number.toString())?.id,
                )
            }
    }

    private suspend fun findOpds(place: CopyPlace, book: CatalogBook): List<BookCopy> {
        val server = servers.record(place.sourceId) ?: throw IllegalStateException("removed")
        val root = sources.serverFeed(server, server.url)
        val url = sources.serverSearch(server, root, BookCatalogs.copyQuery(book, withAuthor = false))
            ?: throw OpdsException.Invalid("this server has no search")
        val feed = sources.serverFeed(server, url)
        val found = feed.publications + feed.groups.flatMap { it.publications }
        return found.filter { BookCatalogs.isCopy(book, it.title, it.authors) }.map {
            BookCopy(
                place = place,
                id = it.key,
                title = it.title,
                authors = it.authors,
                cover = it.thumbnail ?: it.cover,
                formats = it.acquisitions.mapNotNull { a -> Opds.pickAcquisition(listOf(a))?.second }.distinct(),
                canAdd = Opds.pickAcquisition(it.acquisitions) != null,
                novelId = sources.inLibrary(server.sourceId, it.key)?.id,
                publication = it,
            )
        }
    }

    private suspend fun findPlugin(place: CopyPlace, book: CatalogBook): List<BookCopy> {
        val items = manager.plugin(place.sourceId).searchNovels(BookCatalogs.copyQuery(book, withAuthor = false), 1)
        return items.filter { BookCatalogs.isCopy(book, it.name, emptyList()) }.map {
            BookCopy(
                place = place,
                id = it.path,
                title = it.name,
                authors = emptyList(),
                cover = it.cover?.takeIf { c -> c.isNotBlank() },
                formats = emptyList(),
                canAdd = true,
                novelId = novels.getBySourceAndUrl(place.sourceId, it.path)?.takeIf { n -> n.favorite }?.id,
                item = it,
            )
        }
    }

    /** Adds [copy] from its place and saves [book]'s ids on the novel; returns the novel's id. */
    suspend fun add(copy: BookCopy, book: CatalogBook): Long {
        val id = when (copy.place.kind) {
            CopyPlace.Kind.GUTENBERG -> sources.addGutenberg(copy.id.toLong()).novelId
            CopyPlace.Kind.OPDS -> {
                val server = servers.record(copy.place.sourceId) ?: throw IllegalStateException("removed")
                sources.addFromServer(server, copy.publication ?: throw IllegalStateException("no entry")).novelId
            }
            CopyPlace.Kind.PLUGIN -> {
                val novel = sync.open(copy.place.sourceId, copy.item ?: throw IllegalStateException("no entry"))
                novels.setFavorite(novel.id, true)
                novel.id
            }
        }
        // The ids are a nicety: the book is in the library either way.
        runCatching { attach(id, book) }
        return id
    }

    /** Saves what the catalogues know about [book] on [novelId]: its ids, and the light novel tag on a web novel. */
    suspend fun attach(novelId: Long, book: CatalogBook) {
        novels.setExternalIds(novelId, book.externalIds())
        if (book.lightNovel) {
            novels.getById(novelId)?.takeIf { it.kind == NovelKind.WEB }
                ?.let { novels.save(it.copy(kind = NovelKind.LIGHT)) }
        }
    }
}
