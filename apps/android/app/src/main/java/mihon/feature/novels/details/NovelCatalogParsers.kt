package mihon.feature.novels.details

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import mihon.feature.novels.books.BookCatalogs

/** Request texts and parsers of the three catalogs, pinned by `details/parse-cases.json` and its recorded answers. */
object NovelCatalogParsers {
    private const val OL_FIELDS = "key,title,subtitle,author_name,first_publish_year,cover_i,isbn,ratings_average," +
        "ratings_count,number_of_pages_median,publisher,subject"

    private const val ANILIST_MEDIA_FIELDS = "id title { userPreferred romaji english native } " +
        "coverImage { large extraLarge } description(asHtml: false) genres averageScore volumes chapters " +
        "startDate { year } siteUrl staff(perPage: 4, sort: RELEVANCE) { edges { role node { name { full } } } }"

    const val ANILIST_SEARCH = "query (\$search: String) { Page(page: 1, perPage: 10) { " +
        "media(type: MANGA, format: NOVEL, search: \$search, isAdult: false) { $ANILIST_MEDIA_FIELDS } } }"

    const val ANILIST_MEDIA = "query (\$id: Int) { Media(id: \$id, type: MANGA) { $ANILIST_MEDIA_FIELDS } }"

    fun anilistSearchVariables(title: String): JsonObject = buildJsonObject { put("search", title) }

    fun anilistMediaVariables(id: Long): JsonObject = buildJsonObject { put("id", id) }

    internal fun encode(text: String): String = buildString {
        for (b in text.trim().toByteArray(Charsets.UTF_8)) {
            val c = (b.toInt() and 0xFF).toChar()
            if (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c in "-._~") {
                append(c)
            } else {
                append('%').append("%02X".format(b.toInt() and 0xFF))
            }
        }
    }

    private fun firstAuthor(author: String?): String? = author?.let(NovelDetailsRules::splitAuthors)?.firstOrNull()

    fun openLibraryUrl(title: String, author: String?, limit: Int): String {
        var url = "https://openlibrary.org/search.json?title=${encode(BookCatalogs.mainTitle(title))}"
        firstAuthor(author)?.let { url += "&author=${encode(it)}" }
        return "$url&limit=$limit&fields=$OL_FIELDS"
    }

    fun openLibraryIdUrl(id: String): String =
        "https://openlibrary.org/search.json?q=key%3A%2Fworks%2F${encode(id)}&limit=1&fields=$OL_FIELDS"

    fun openLibraryWorkUrl(id: String): String = "https://openlibrary.org/works/${encode(id)}.json"

    fun googleBooksSearchUrl(title: String, author: String?, limit: Int): String {
        var q = "intitle:\"${BookCatalogs.mainTitle(title)}\""
        firstAuthor(author)?.let { q += " inauthor:\"$it\"" }
        return "https://www.googleapis.com/books/v1/volumes?q=${encode(q)}&maxResults=$limit&printType=books"
    }

    fun googleBooksVolumeUrl(id: String): String = "https://www.googleapis.com/books/v1/volumes/${encode(id)}"

    // Parsing helpers

    private fun JsonElement?.obj() = this as? JsonObject

    private fun JsonElement?.text(): String? =
        (this as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.trim()?.takeIf { it.isNotEmpty() }

    private fun JsonElement?.long(): Long? = (this as? JsonPrimitive)?.takeIf { !it.isString }?.longOrNull

    private fun JsonElement?.double(): Double? = (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull

    private fun JsonElement?.array(): List<JsonElement> = (this as? JsonArray).orEmpty()

    private fun JsonElement?.strings(): List<String> = array().mapNotNull { it.text() }

    private fun oneDecimal(x: Double) = Math.floor(x * 10 + 0.5) / 10

    private fun genres(list: List<String>): List<String> {
        val out = mutableListOf<String>()
        for (g in list) if (out.none { it.equals(g, ignoreCase = true) }) out.add(g)
        return out.take(NovelDetailsRules.MAX_GENRES)
    }

    private fun isbn(list: List<String>): String? {
        val clean = list.map { it.replace("-", "") }
        return clean.firstOrNull { it.length == 13 && it.all { c -> c in '0'..'9' } }
            ?: clean.firstOrNull { it.length == 10 && it.take(9).all { c -> c in '0'..'9' } }
    }

    private fun https(url: String) = if (url.startsWith("http://")) "https://${url.removePrefix("http://")}" else url

    /**
     * Plain text from a catalog's description: `<br>` and `</p>` become line breaks, other tags go, entities decode,
     * blank runs shrink to one blank line.
     */
    fun cleanText(raw: String): String {
        val chars = raw.replace("\r\n", "\n").replace('\r', '\n').toList()
        val out = StringBuilder()
        var i = 0
        while (i < chars.size) {
            val c = chars[i]
            val next = chars.getOrNull(i + 1)
            val tagStart =
                c == '<' && next != null && (next in 'a'..'z' || next in 'A'..'Z' || next == '/' || next == '!')
            val end = if (tagStart) (i until chars.size).firstOrNull { chars[it] == '>' }?.minus(i) else null
            if (end != null) {
                val tag = chars.subList(i + 1, i + end).joinToString("").lowercase()
                val name = tag.trimStart('/').split(Regex("[^a-zA-Z0-9]")).firstOrNull().orEmpty()
                if (name == "br") {
                    out.append('\n')
                } else if (tag.startsWith('/') && name in setOf("p", "div", "h1", "h2", "h3", "blockquote")) {
                    out.append("\n\n")
                } else if (tag.startsWith('/') && name == "li") {
                    out.append('\n')
                }
                i += end + 1
            } else {
                out.append(c)
                i++
            }
        }
        val decoded = out.toString()
            .replace("&nbsp;", " ")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
            .replace("&amp;", "&")
        val cleaned = mutableListOf<String>()
        for (line in decoded.split('\n').map { it.trimEnd() }) {
            if (line.isEmpty() && (cleaned.isEmpty() || cleaned.last().isEmpty())) continue
            cleaned.add(line)
        }
        return cleaned.joinToString("\n").trim()
    }

    private fun volumeWord(w: String) = w in setOf("vol", "volume", "book", "part", "bk", "no")

    /** `Name (Series #2)`, `(Series, Book 2)`, `(Series Vol. 2)`: the series and the position, from a trailing bracket. */
    fun seriesFromTitle(title: String): DetailsSeries? {
        val trimmed = title.trim()
        if (!trimmed.endsWith(')')) return null
        val stripped = trimmed.dropLast(1)
        val open = stripped.lastIndexOf('(')
        if (open < 0) return null
        val inner = stripped.substring(open + 1)
        val name: String
        val number: String
        val hash = inner.indexOf('#')
        if (hash >= 0) {
            name = inner.substring(0, hash)
            number = inner.substring(hash + 1)
        } else {
            val words = inner.split(Regex("\\s+")).filter { it.isNotEmpty() }
            val n = words.size
            if (n < 3 || !volumeWord(words[n - 2].trimEnd('.').lowercase())) return null
            val at = inner.lastIndexOf(words[n - 2])
            if (at < 0) return null
            name = inner.substring(0, at)
            number = words[n - 1]
        }
        val cleanName = name.trim().trimEnd(',', ';', ':').trim()
        val position = number.trim().toDoubleOrNull()?.takeIf { it.isFinite() } ?: return null
        return cleanName.takeIf { it.isNotEmpty() }?.let { DetailsSeries(it, position) }
    }

    private fun titled(title: String, subtitle: String?): String {
        val s = subtitle?.trim()?.takeIf { it.isNotEmpty() }
        return if (s != null && !title.lowercase().contains(s.lowercase())) "${title.trim()}: $s" else title.trim()
    }

    private fun openLibraryDoc(d: JsonObject): CatalogDetails? {
        val key = (d["key"] as? JsonPrimitive)?.contentOrNull ?: return null
        val id = key.removePrefix("/works/").takeIf { it != key && it.isNotEmpty() } ?: return null
        val title = d["title"].text() ?: return null
        val full = titled(title, (d["subtitle"] as? JsonPrimitive)?.contentOrNull)
        return CatalogDetails(
            catalog = DetailsCatalog.OPEN_LIBRARY,
            id = id,
            title = full,
            authors = d["author_name"].strings(),
            year = d["first_publish_year"].long()?.toInt(),
            coverUrl = d["cover_i"].long()?.takeIf { it > 0 }
                ?.let { "https://covers.openlibrary.org/b/id/$it-L.jpg" },
            genres = genres(d["subject"].strings()),
            rating = d["ratings_average"].double()?.takeIf { it > 0 }?.let(::oneDecimal),
            ratingCount = d["ratings_count"].long()?.takeIf { it > 0 },
            pages = d["number_of_pages_median"].long()?.takeIf { it > 0 },
            publisher = d["publisher"].strings().firstOrNull(),
            isbn = isbn(d["isbn"].strings()),
            series = seriesFromTitle(full),
            linkUrl = "https://openlibrary.org/works/$id",
        )
    }

    /** Open Library's `search.json`: one candidate per work. */
    fun parseOpenLibrary(json: JsonObject): List<CatalogDetails> =
        json["docs"].array().mapNotNull { (it as? JsonObject)?.let(::openLibraryDoc) }

    /** The description of `/works/<id>.json` (a string, or `{"value": ...}`). */
    fun parseOpenLibraryWork(json: JsonObject): String? {
        val raw = json["description"].text() ?: json["description"].obj()?.get("value").text() ?: return null
        return cleanText(raw).takeIf { it.isNotEmpty() }
    }

    private fun googleVolume(item: JsonObject): CatalogDetails? {
        val info = item["volumeInfo"].obj() ?: JsonObject(emptyMap())
        val id = item["id"].text() ?: return null
        val title = info["title"].text() ?: return null
        val subtitle = (info["subtitle"] as? JsonPrimitive)?.contentOrNull
        val images = info["imageLinks"].obj()
        val ids = info["industryIdentifiers"].array().mapNotNull { it as? JsonObject }
            .filter { (it["type"] as? JsonPrimitive)?.contentOrNull in setOf("ISBN_13", "ISBN_10") }
            .mapNotNull { it["identifier"].text() }
        return CatalogDetails(
            catalog = DetailsCatalog.GOOGLE_BOOKS,
            id = id,
            title = titled(title, subtitle),
            authors = info["authors"].strings(),
            year = (info["publishedDate"] as? JsonPrimitive)?.contentOrNull?.take(4)?.toIntOrNull(),
            coverUrl = listOf("extraLarge", "large", "medium", "thumbnail", "smallThumbnail")
                .firstNotNullOfOrNull { images?.get(it).text() }
                ?.let { https(it).replace("&edge=curl", "") },
            description = info["description"].text()?.let(::cleanText)?.takeIf { it.isNotEmpty() },
            genres = genres(
                info["categories"].strings().flatMap { c -> c.split('/').map { it.trim() } }.filter { it.isNotEmpty() },
            ),
            rating = info["averageRating"].double()?.takeIf { it > 0 }?.let(::oneDecimal),
            ratingCount = info["ratingsCount"].long()?.takeIf { it > 0 },
            pages = info["pageCount"].long()?.takeIf { it > 0 },
            publisher = info["publisher"].text(),
            isbn = isbn(ids),
            series = seriesFromTitle(title) ?: subtitle?.let { seriesFromTitle("(${it.trim()})") },
            linkUrl = info["infoLink"].text()?.let(::https) ?: "https://books.google.com/books?id=$id",
        )
    }

    /** Google Books `volumes?q=`: one candidate per item. */
    fun parseGoogleBooks(json: JsonObject): List<CatalogDetails> =
        json["items"].array().mapNotNull { (it as? JsonObject)?.let(::googleVolume) }

    /** Google Books `volumes/<id>`. */
    fun parseGoogleVolume(json: JsonObject): CatalogDetails? = googleVolume(json)

    private fun anilistMedia(m: JsonObject): CatalogDetails? {
        val id = m["id"].long()?.takeIf { it > 0 } ?: return null
        val t = m["title"].obj()
        val names = listOf("userPreferred", "english", "romaji", "native").mapNotNull { t?.get(it).text() }
        if (names.isEmpty()) return null
        val title = names.first()
        val alt = names.drop(1).filter { it != title }.fold(listOf<String>()) { acc, n ->
            if (acc.lastOrNull() == n) acc else acc + n
        }
        val story = m["staff"].obj()?.get("edges").array().mapNotNull { it as? JsonObject }.mapNotNull { e ->
            val name = e["node"].obj()?.get("name").obj()?.get("full").text() ?: return@mapNotNull null
            name.takeIf { (e["role"] as? JsonPrimitive)?.contentOrNull.orEmpty().lowercase().contains("story") }
        }
        val cover = m["coverImage"].obj()
        return CatalogDetails(
            catalog = DetailsCatalog.ANILIST,
            id = id.toString(),
            title = title,
            altTitles = alt,
            authors = story,
            year = m["startDate"].obj()?.get("year").long()?.toInt(),
            coverUrl = cover?.get("extraLarge").text() ?: cover?.get("large").text(),
            description = m["description"].text()?.let(::cleanText)?.takeIf { it.isNotEmpty() },
            genres = genres(m["genres"].strings()),
            rating = m["averageScore"].double()?.takeIf { it > 0 }?.let { oneDecimal(it / 20.0) },
            linkUrl = m["siteUrl"].text() ?: "https://anilist.co/manga/$id",
        )
    }

    /** AniList `data.Page.media`. */
    fun parseAnilist(json: JsonObject): List<CatalogDetails> =
        json["data"].obj()?.get("Page").obj()?.get("media").array()
            .mapNotNull { (it as? JsonObject)?.let(::anilistMedia) }

    /** AniList `data.Media`. */
    fun parseAnilistMedia(json: JsonObject): CatalogDetails? =
        json["data"].obj()?.get("Media").obj()?.let(::anilistMedia)
}
