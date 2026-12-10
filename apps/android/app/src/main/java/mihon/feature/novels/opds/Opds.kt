package mihon.feature.novels.opds

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.jsoup.Jsoup
import org.jsoup.nodes.CDataNode
import org.jsoup.nodes.Element
import org.jsoup.nodes.TextNode
import org.jsoup.parser.Parser
import java.util.Base64

/**
 * OPDS 1.2 (Atom) and 2.0 (JSON) catalogs read into one model; the rules are in
 * `contracts/fixtures/novels/README.md`. No network here: the caller fetches, this reads.
 */
object Opds {
    private const val ACQUISITION = "http://opds-spec.org/acquisition"
    private const val OPEN_ACCESS = "http://opds-spec.org/acquisition/open-access"
    private const val IMAGE = "http://opds-spec.org/image"
    private const val THUMBNAIL = "http://opds-spec.org/image/thumbnail"
    private const val STANZA_COVER = "x-stanza-cover-image"
    private const val STANZA_THUMBNAIL = "x-stanza-cover-image-thumbnail"

    private const val BOM = 0xFEFF.toChar()
    private val DOCTYPE = Regex("<!DOCTYPE[^>\\[]*(\\[[^\\]]*])?\\s*>", RegexOption.IGNORE_CASE)
    private val json = Json { ignoreUnknownKeys = true }
    private val scheme = Regex("^[a-zA-Z][a-zA-Z0-9+.-]*:")
    private val skippedRels =
        setOf("self", "alternate", "start", "up", "next", "previous", "prev", "first", "last", "search")
    private val blocks = setOf("p", "div", "br", "li", "ul", "ol", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6")

    // URLs

    /**
     * [href] against [base] (RFC 3986); a `{variable}` of a URI template survives. Other schemes (`data:`) come back
     * as they are. Null for an empty href or a base that is not an http(s) URL.
     */
    fun resolve(base: String, href: String): String? {
        val trimmed = href.trim()
        if (trimmed.isEmpty()) return null
        val root = base.toHttpUrlOrNull() ?: return null
        if (scheme.containsMatchIn(trimmed) && !trimmed.startsWith("http", ignoreCase = true)) return trimmed
        // The URL class escapes braces, so they are plain words for the join and braces again after.
        val safe = trimmed.replace("{", OPEN).replace("}", CLOSE)
        val joined = root.resolve(safe)?.toString() ?: return null
        return joined.replace(OPEN, "{").replace(CLOSE, "}")
    }

    private const val OPEN = "Xq0penqX"
    private const val CLOSE = "XqC1oseqX"

    /** The percent-encoding of one URL component: everything but `A-Z a-z 0-9 - . _ ~`. */
    fun encodeComponent(text: String): String = buildString {
        for (b in text.toByteArray(Charsets.UTF_8)) {
            val c = b.toInt() and 0xFF
            val ch = c.toChar()
            if (c < 128 && (ch.isLetterOrDigit() || ch in "-._~")) append(ch) else append('%').append("%02X".format(c))
        }
    }

    private fun templateValue(name: String, terms: String, page: Int): String? = when (name) {
        "searchTerms", "query" -> encodeComponent(terms)
        "startPage", "page" -> page.coerceAtLeast(1).toString()
        "startIndex" -> "1"
        else -> null
    }

    /**
     * Fills an OpenSearch (`{searchTerms}`, `{startPage?}`) or RFC 6570 (`{?query,page}`, `{&query}`) template. Known
     * variables are `searchTerms` / `query` (percent-encoded) and `startPage` / `page`; `startIndex` is 1; any other
     * variable is empty (and left out of a `{?...}` list).
     */
    fun expandTemplate(template: String, terms: String, page: Int = 1): String = buildString {
        var rest = template
        while (true) {
            val open = rest.indexOf('{')
            if (open < 0) break
            append(rest, 0, open)
            val close = rest.indexOf('}', open)
            if (close < 0) {
                append(rest.substring(open))
                return@buildString
            }
            val body = rest.substring(open + 1, close)
            rest = rest.substring(close + 1)
            if (body.firstOrNull() == '?' || body.firstOrNull() == '&') {
                val pairs = body.drop(1).split(',').mapNotNull {
                    val name = it.trim().trimEnd('*')
                    templateValue(name, terms, page)?.let { value -> "$name=$value" }
                }
                if (pairs.isNotEmpty()) append(body[0]).append(pairs.joinToString("&"))
            } else {
                templateValue(body.trimEnd('?').trim(), terms, page)?.let(::append)
            }
        }
        append(rest)
    }

    /** `Basic base64(user:password)`; null when both are empty. Send it only to the server's own origin. */
    fun basicAuthHeader(user: String, password: String): String? {
        if (user.isEmpty() && password.isEmpty()) return null
        return "Basic " + Base64.getEncoder().encodeToString("$user:$password".toByteArray(Charsets.UTF_8))
    }

    // Choosing a download

    /**
     * The file to download: an EPUB first (Project Gutenberg's "epub3.images", then "epub.images", then a plain one,
     * then "noimages"), a PDF when there is no EPUB. Other types (kepub, mobi, azw3) are not read.
     */
    fun pickAcquisition(list: List<OpdsAcquisition>): Pair<OpdsAcquisition, OpdsBookFormat>? = list
        .mapNotNull { a ->
            val kind = a.type.substringBefore(';').trim().lowercase()
            when (kind) {
                "application/epub+zip" -> {
                    val rank = when {
                        "epub3.images" in a.href -> 0
                        "epub.images" in a.href -> 1
                        "noimages" in a.href -> 3
                        else -> 2
                    }
                    Triple(rank, a, OpdsBookFormat.EPUB)
                }
                "application/pdf" -> Triple(5, a, OpdsBookFormat.PDF)
                else -> null
            }
        }
        .minByOrNull { it.first }
        ?.let { it.second to it.third }

    // Reading a catalog

    /** Reads an OPDS 1 (Atom) or OPDS 2 (JSON) page fetched from [base]. */
    fun parseFeed(body: String, base: String): OpdsFeed {
        if (base.toHttpUrlOrNull() == null) throw OpdsException.Invalid("not a URL: $base")
        val text = body.trimStart(BOM).trimStart()
        return when (text.firstOrNull()) {
            '{' -> parseJson(
                runCatching {
                    json.parseToJsonElement(text)
                }.getOrElse { throw OpdsException.Invalid(it.message.orEmpty()) },
                base,
            )
            '<' -> parseAtom(text, base)
            else -> throw OpdsException.NotAFeed()
        }
    }

    /**
     * The Atom search template of an OpenSearch description fetched from [base]: the `Url` of type
     * `application/atom+xml` (OPDS catalog first), else `application/opds+json`.
     */
    fun parseOpenSearch(body: String, base: String): String {
        val root = parseXml(body)
        if (root.name() != "OpenSearchDescription") throw OpdsException.NotAFeed()
        val urls = root.children("Url").mapNotNull { u ->
            val type = u.attr("type").takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val template = u.attr("template").takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            type.lowercase() to template
        }
        fun pick(wanted: String) = urls.filter { it.first.startsWith(wanted) }
            .let { list -> list.firstOrNull { "opds-catalog" in it.first } ?: list.firstOrNull() }
            ?.second
        return (pick("application/atom+xml") ?: pick("application/opds+json"))?.let { resolve(base, it) }
            ?: throw OpdsException.Invalid("the description has no catalog search")
    }

    private fun relHas(rel: String, wanted: String) = rel.split(Regex("\\s+")).any { it == wanted }

    private fun isAcquisitionRel(rel: String) = relHas(rel, ACQUISITION) || relHas(rel, OPEN_ACCESS)

    private fun mediaIs(type: String, prefix: String) = type.trim().lowercase().startsWith(prefix)

    private class SearchParts {
        var description: String? = null
        var template: String? = null

        fun offer(href: String, type: String, base: String) {
            val url = resolve(base, href) ?: return
            if (mediaIs(type, "application/opensearchdescription+xml")) {
                if (description == null) description = url
            } else if ('{' in url) {
                if (template == null) template = url
            }
        }

        fun finish() = if (description != null || template != null) OpdsSearch(description, template) else null
    }

    // OPDS 1: Atom

    private fun Element.name() = tagName().substringAfterLast(':')

    private fun Element.children(name: String) = children().filter { it.name() == name }

    private fun Element.first(name: String) = children(name).firstOrNull()

    /** Plain text: tags dropped, block boundaries (`p`, `div`, `br`, `li`, headings) and white space runs one space. */
    private fun Element.plain(): String {
        val out = StringBuilder()
        fun walk(e: Element) {
            for (node in e.childNodes()) {
                when (node) {
                    is CDataNode -> out.append(node.wholeText)
                    is TextNode -> out.append(node.wholeText)
                    is Element -> {
                        val block = node.name() in blocks
                        if (block) out.append(' ')
                        walk(node)
                        if (block) out.append(' ')
                    }
                }
            }
        }
        walk(this)
        return out.toString().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
    }

    private fun Element?.text(): String? = this?.plain()?.takeIf { it.isNotEmpty() }

    private fun parseXml(text: String): Element {
        // A catalog has no use for a DOCTYPE (jsoup ignores entities it declares anyway), and HTML entities in it
        // (`&nbsp;`) are plain text here.
        val cleaned = text.trimStart(BOM).replace(DOCTYPE, "")
        val doc = Jsoup.parse(cleaned, "", Parser.xmlParser())
        return doc.children().firstOrNull() ?: throw OpdsException.Invalid("empty document")
    }

    private class AtomLink(val rel: String, val href: String, val type: String)

    private fun atomLinks(e: Element, base: String): List<AtomLink> = e.children("link").mapNotNull { l ->
        val href = resolve(base, l.attr("href").takeIf { it.isNotEmpty() } ?: return@mapNotNull null)
            ?: return@mapNotNull null
        AtomLink(l.attr("rel"), href, l.attr("type"))
    }

    private fun parseAtom(text: String, base: String): OpdsFeed {
        val root = parseXml(text)
        if (root.name() != "feed") throw OpdsException.NotAFeed()
        var next: String? = null
        var previous: String? = null
        val search = SearchParts()
        for (l in atomLinks(root, base)) {
            when {
                relHas(l.rel, "next") -> if (next == null) next = l.href
                relHas(l.rel, "previous") || relHas(l.rel, "prev") -> if (previous == null) previous = l.href
                relHas(l.rel, "search") -> search.offer(l.href, l.type, base)
            }
        }
        val navigation = mutableListOf<OpdsNavLink>()
        val publications = mutableListOf<OpdsPublication>()
        for (entry in root.children("entry")) {
            val links = atomLinks(entry, base)
            val title = entry.first("title").text().orEmpty()
            val summary = entry.first("summary").text() ?: entry.first("content").text()
            val acquisitions = links.filter { isAcquisitionRel(it.rel) }.map { OpdsAcquisition(it.href, it.type) }
            if (acquisitions.isNotEmpty()) {
                fun image(vararg names: String) = links.firstOrNull { l -> names.any { relHas(l.rel, it) } }?.href
                publications += OpdsPublication(
                    id = entry.first("id").text(),
                    title = title.ifEmpty { "Untitled" },
                    authors = entry.children("author").mapNotNull { it.first("name").text() },
                    summary = summary,
                    language = entry.first("language").text(),
                    cover = image(IMAGE, STANZA_COVER),
                    thumbnail = image(THUMBNAIL, STANZA_THUMBNAIL),
                    acquisitions = acquisitions,
                )
                continue
            }
            // No book to take: a link to another catalog page, or nothing (a web page, a purchase).
            val go = links.firstOrNull { l ->
                mediaIs(l.type, "application/atom+xml") &&
                    l.rel.split(Regex("\\s+")).none { it in skippedRels } &&
                    !relHas(l.rel, IMAGE) && !relHas(l.rel, THUMBNAIL)
            }
            if (go != null) navigation += OpdsNavLink(title, go.href, summary)
        }
        return OpdsFeed(
            title = root.first("title").plainOrEmpty(),
            navigation = navigation,
            publications = publications,
            next = next,
            previous = previous,
            search = search.finish(),
        )
    }

    private fun Element?.plainOrEmpty() = this?.plain().orEmpty()

    // OPDS 2: JSON

    private fun JsonElement?.str(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }
        ?.content?.trim()?.takeIf { it.isNotEmpty() }

    private fun JsonElement?.obj() = this as? JsonObject

    private fun JsonElement?.list(): List<JsonElement> = (this as? JsonArray) ?: emptyList()

    private fun JsonObject.rels(): List<String> = when (val rel = this["rel"]) {
        is JsonPrimitive -> rel.contentOrNull?.split(Regex("\\s+"))?.filter { it.isNotEmpty() }.orEmpty()
        is JsonArray -> rel.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
        else -> emptyList()
    }

    private fun JsonObject.href(base: String): String? = (this["href"] as? JsonPrimitive)?.contentOrNull?.let {
        resolve(base, it)
    }

    private fun navOf(list: JsonElement?, base: String) = list.list().mapNotNull { n ->
        val o = n.obj() ?: return@mapNotNull null
        o["title"] ?: return@mapNotNull null
        OpdsNavLink(o["title"].str().orEmpty(), o.href(base) ?: return@mapNotNull null, null)
    }

    private fun authorsOf(v: JsonElement?): List<String> {
        fun one(e: JsonElement): String? = when (e) {
            is JsonPrimitive -> e.str()
            is JsonObject -> e["name"].str()
            else -> null
        }
        return if (v is JsonArray) v.mapNotNull(::one) else v?.let(::one)?.let { listOf(it) }.orEmpty()
    }

    private fun publicationOf(p: JsonElement, base: String): OpdsPublication? {
        val root = p.obj() ?: return null
        val meta = root["metadata"].obj() ?: return null
        val links = root["links"].list().mapNotNull { it.obj() }
        val acquisitions = links.filter { l -> l.rels().any(::isAcquisitionRel) }.mapNotNull { l ->
            OpdsAcquisition(
                l.href(base) ?: return@mapNotNull null,
                (l["type"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
            )
        }
        if (acquisitions.isEmpty()) return null
        fun byRel(wanted: String) = links.firstOrNull { wanted in it.rels() }?.href(base)
        // The widest image is the cover and the narrowest the thumbnail (one image, or all of one width, is a cover).
        val images = root["images"].list().mapNotNull { it.obj() }.mapNotNull { i ->
            val href = i.href(base) ?: return@mapNotNull null
            ((i["width"] as? JsonPrimitive)?.intOrNull ?: 0) to href
        }
        var cover: String? = null
        var thumbnail: String? = null
        if (images.isNotEmpty()) {
            val widest = images.indices.maxWithOrNull(compareBy<Int> { images[it].first }.thenByDescending { it })!!
            val narrowest = images.indices.minWithOrNull(compareBy<Int> { images[it].first }.thenBy { it })!!
            cover = images[widest].second
            if (widest != narrowest &&
                images[widest].first != images[narrowest].first
            ) {
                thumbnail = images[narrowest].second
            }
        }
        val language = when (val l = meta["language"]) {
            is JsonArray -> l.firstNotNullOfOrNull { it.str() }
            else -> l.str()
        }
        return OpdsPublication(
            id = meta["identifier"].str() ?: byRel("self"),
            title = meta["title"].str() ?: "Untitled",
            authors = authorsOf(meta["author"]),
            summary = meta["description"].str(),
            language = language,
            cover = cover ?: byRel(IMAGE),
            thumbnail = thumbnail ?: byRel(THUMBNAIL),
            acquisitions = acquisitions,
        )
    }

    private fun publicationsOf(list: JsonElement?, base: String) = list.list().mapNotNull { publicationOf(it, base) }

    private fun parseJson(value: JsonElement, base: String): OpdsFeed {
        val root = value.obj() ?: throw OpdsException.NotAFeed()
        var next: String? = null
        var previous: String? = null
        val search = SearchParts()
        for (link in root["links"].list().mapNotNull { it.obj() }) {
            val href = (link["href"] as? JsonPrimitive)?.contentOrNull ?: continue
            val type = (link["type"] as? JsonPrimitive)?.contentOrNull.orEmpty()
            for (rel in link.rels()) {
                when (rel) {
                    "next" -> if (next == null) next = link.href(base)
                    "previous", "prev" -> if (previous == null) previous = link.href(base)
                    "search" -> search.offer(href, type, base)
                }
            }
        }
        val groups = root["groups"].list().mapNotNull { it.obj() }.map { g ->
            OpdsGroup(
                title = g["metadata"].obj()?.get("title").str().orEmpty(),
                href = g["links"].list().mapNotNull { it.obj() }.firstOrNull { "self" in it.rels() }?.href(base),
                navigation = navOf(g["navigation"], base),
                publications = publicationsOf(g["publications"], base),
            )
        }
        return OpdsFeed(
            title = root["metadata"].obj()?.get("title").str().orEmpty(),
            navigation = navOf(root["navigation"], base),
            publications = publicationsOf(root["publications"], base),
            groups = groups,
            next = next,
            previous = previous,
            search = search.finish(),
        )
    }
}
