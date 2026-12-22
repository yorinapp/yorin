package mihon.feature.novels.books

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import mihon.feature.novels.opds.Opds
import java.text.Normalizer

/** One book, merged over the catalogues that know it. Ids stay null where a catalogue does not list it. */
data class CatalogBook(
    val title: String,
    val authors: List<String> = emptyList(),
    val year: Int? = null,
    val coverUrl: String? = null,
    val description: String? = null,
    /** ISBN-13 where known, else ISBN-10. */
    val isbn: String? = null,
    /** The Open Library work id (`OL27482W`). */
    val openLibrary: String? = null,
    val google: String? = null,
    val anilist: String? = null,
    /** A light novel (AniList's format NOVEL): the library tags it as one. */
    val lightNovel: Boolean = false,
) {
    /** The `novel_external_id` pairs this book gives (Google's id is not stored). */
    fun externalIds(): Map<String, String> = buildMap {
        openLibrary?.let { put("openlibrary", it) }
        isbn?.let { put("isbn", it) }
        anilist?.let { put("anilist", it) }
    }
}

/**
 * Book search and metadata: Open Library, Google Books and AniList light novels merged into one [CatalogBook], and the
 * rule for "Find a copy". Ported from desktop's `yorin_novel::books`, tested on its samples.
 *
 * - Open Library: `search.json`, `trending/daily.json`, covers by cover id (no key; checked 2026-12-07).
 * - Google Books: documented to work without a key, but its shared keyless quota answered HTTP 429 when checked
 *   (2026-12-07), so it is only a second source: a failure leaves Open Library's answer alone.
 */
object BookCatalogs {
    /** Generic, nothing about the user. */
    const val USER_AGENT = "Yorin (https://yorin.app)"

    private const val OPEN_LIBRARY_SEARCH = "https://openlibrary.org/search.json"
    private const val OPEN_LIBRARY_TRENDING = "https://openlibrary.org/trending/daily.json"
    private const val OPEN_LIBRARY_COVERS = "https://covers.openlibrary.org"
    private const val GOOGLE_BOOKS = "https://www.googleapis.com/books/v1/volumes"

    fun openLibrarySearchUrl(query: String, limit: Int): String =
        "$OPEN_LIBRARY_SEARCH?q=${Opds.encodeComponent(query.trim())}&limit=$limit" +
            "&fields=key,title,subtitle,author_name,first_publish_year,cover_i,isbn"

    fun openLibraryTrendingUrl(limit: Int): String = "$OPEN_LIBRARY_TRENDING?limit=$limit"

    /** A cover by its Open Library cover id (`M` is about 180 px wide). */
    fun openLibraryCover(coverId: Long): String = "$OPEN_LIBRARY_COVERS/b/id/$coverId-M.jpg"

    fun googleBooksUrl(query: String, limit: Int): String =
        "$GOOGLE_BOOKS?q=${Opds.encodeComponent(query.trim())}&maxResults=$limit&printType=books" +
            "&fields=items(id,volumeInfo(title,subtitle,authors,publishedDate,description," +
            "industryIdentifiers,imageLinks))"

    // Parsing

    private fun JsonElement?.obj() = this as? JsonObject

    private fun JsonElement?.text(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    private fun JsonElement?.long(): Long? = (this as? JsonPrimitive)?.longOrNull

    private fun strings(v: JsonElement?): List<String> = (v as? JsonArray).orEmpty()
        .mapNotNull { it.text()?.trim() }
        .filter { it.isNotEmpty() }

    /** An ISBN-13 from a list, else the first ISBN-10 (digits and a trailing X). */
    private fun bestIsbn(list: List<String>): String? {
        val clean = list.map { it.replace("-", "") }
        return clean.firstOrNull { it.length == 13 && it.all(Char::isDigit) }
            ?: clean.firstOrNull { it.length == 10 && it.take(9).all(Char::isDigit) }
    }

    private fun workId(key: String): String? = key.removePrefix("/works/").takeIf { it != key && it.isNotEmpty() }

    /** "Title: Subtitle" unless the subtitle is already in the title. */
    private fun titled(title: String, subtitle: String?): String {
        val sub = subtitle?.trim()?.takeIf { it.isNotEmpty() }
        return if (sub != null &&
            !title.lowercase().contains(sub.lowercase())
        ) {
            "${title.trim()}: $sub"
        } else {
            title.trim()
        }
    }

    /** The books in an Open Library answer: `docs` of `search.json`, or `works` of the trending lists. */
    fun parseOpenLibrary(json: JsonObject): List<CatalogBook> {
        val list = (json["docs"] as? JsonArray) ?: (json["works"] as? JsonArray) ?: return emptyList()
        return list.mapNotNull { element ->
            val d = element.obj() ?: return@mapNotNull null
            val title = d["title"].text()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            CatalogBook(
                title = titled(title, d["subtitle"].text()),
                authors = strings(d["author_name"]),
                year = (d["first_publish_year"] as? JsonPrimitive)?.intOrNull,
                coverUrl = d["cover_i"].long()?.takeIf { it > 0 }?.let(::openLibraryCover),
                isbn = bestIsbn(strings(d["isbn"])),
                openLibrary = d["key"].text()?.let(::workId),
            )
        }
    }

    /** A Google Books thumbnail over https (the API answers `http://`). */
    private fun https(url: String) = if (url.startsWith("http://")) "https://${url.removePrefix("http://")}" else url

    fun parseGoogleBooks(json: JsonObject): List<CatalogBook> = (json["items"] as? JsonArray).orEmpty().mapNotNull {
        val item = it.obj() ?: return@mapNotNull null
        val info = item["volumeInfo"].obj() ?: return@mapNotNull null
        val title = info["title"].text()?.takeIf { t -> t.isNotBlank() } ?: return@mapNotNull null
        val ids = (info["industryIdentifiers"] as? JsonArray).orEmpty().mapNotNull { id ->
            val o = id.obj() ?: return@mapNotNull null
            o["identifier"].text()?.takeIf { o["type"].text() in setOf("ISBN_13", "ISBN_10") }
        }
        val images = info["imageLinks"].obj()
        CatalogBook(
            title = titled(title, info["subtitle"].text()),
            authors = strings(info["authors"]),
            year = info["publishedDate"].text()?.take(4)?.toIntOrNull(),
            coverUrl = (images?.get("thumbnail").text() ?: images?.get("smallThumbnail").text())?.let(::https),
            description = info["description"].text()?.trim()?.takeIf { d -> d.isNotEmpty() },
            isbn = bestIsbn(ids),
            google = item["id"].text(),
        )
    }

    // Merging

    /** Lowercase, NFKC, words of letters and digits only, single spaces. */
    internal fun normalise(text: String): String = Normalizer.normalize(text, Normalizer.Form.NFKC).lowercase()
        .split(Regex("[^\\p{L}\\p{N}]+"))
        .filter { it.isNotEmpty() }
        .joinToString(" ")

    /** The title without its subtitle ("Title: Subtitle", "Title (series)"). */
    fun mainTitle(title: String): String {
        val cut = title.indexOfFirst { it == ':' || it == '(' }.takeIf { it >= 0 } ?: title.length
        return title.substring(0, cut).trim()
    }

    private fun lastWord(name: String) = name.substringAfterLast(' ')

    /** The key two catalogue entries of one book share: the main title and first author's surname. */
    private fun keyOf(b: CatalogBook): String {
        val surname = b.authors.firstOrNull()?.let { normalise(lastWord(it)) }.orEmpty()
        return "${normalise(mainTitle(b.title))}|$surname"
    }

    /**
     * Merges lists of results, each in relevance order: lists interleave (every catalogue's best match first), a book
     * two catalogues share becomes one (the first copy leads, gaps in it are filled from the others), and [limit] caps
     * the result.
     */
    fun merge(lists: List<List<CatalogBook>>, limit: Int): List<CatalogBook> {
        val out = mutableListOf<CatalogBook>()
        val longest = lists.maxOfOrNull { it.size } ?: 0
        for (i in 0 until longest) {
            for (list in lists) {
                val b = list.getOrNull(i) ?: continue
                val key = keyOf(b)
                val at = out.indexOfFirst { o -> keyOf(o) == key || (o.isbn != null && o.isbn == b.isbn) }
                if (at >= 0) out[at] = fill(out[at], b) else out += b
            }
        }
        return out.take(limit)
    }

    private fun fill(into: CatalogBook, from: CatalogBook) = into.copy(
        authors = into.authors.ifEmpty { from.authors },
        year = into.year ?: from.year,
        coverUrl = into.coverUrl ?: from.coverUrl,
        description = into.description ?: from.description,
        isbn = into.isbn ?: from.isbn,
        openLibrary = into.openLibrary ?: from.openLibrary,
        google = into.google ?: from.google,
        anilist = into.anilist ?: from.anilist,
        lightNovel = into.lightNovel || from.lightNovel,
    )

    // Find a copy

    /**
     * What to type in a source's search box for [book]: the title without its subtitle, plus the first author's
     * surname for catalogues that search authors too ([withAuthor]).
     */
    fun copyQuery(book: CatalogBook, withAuthor: Boolean): String {
        val title = mainTitle(book.title)
        val author = book.authors.firstOrNull()?.takeIf { withAuthor } ?: return title
        return "$title ${lastWord(author)}"
    }

    private fun words(text: String) = normalise(text).split(' ').filter { it.isNotEmpty() }

    /** Surnames of "Last, First" and "First Last" names alike (Gutenberg lists "Tolkien, J. R. R."). */
    private fun surnames(authors: List<String>): List<String> = authors.flatMap { a ->
        val name = if (',' in a) a.substringBefore(',') else lastWord(a)
        words(name)
    }.filter { it.length > 1 }

    /**
     * Whether a source's result ([title], and [authors] where the source gives them) is the book looked for: the same
     * title (after dropping a subtitle and the `a`/`an`/`the` lead), or one containing the other when the shorter has
     * at least two words; and, when both sides name authors, a surname in common.
     */
    fun isCopy(book: CatalogBook, title: String, authors: List<String>): Boolean {
        fun strip(t: String): List<String> {
            val w = words(mainTitle(t))
            return if (w.size > 1 && w[0] in setOf("the", "a", "an")) w.drop(1) else w
        }
        val want = strip(book.title)
        val got = strip(title)
        if (want.isEmpty() || got.isEmpty()) return false
        val (short, long) = if (want.size <= got.size) want to got else got to want
        val inside = short.size >= 2 && long.windowed(short.size).any { it == short }
        if (want != got && !inside) return false
        val a = surnames(book.authors)
        val b = surnames(authors)
        return a.isEmpty() || b.isEmpty() || a.any { it in b }
    }
}
