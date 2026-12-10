package mihon.core.archive

import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import org.jsoup.parser.Parser
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

/** The entries of an EPUB container, by zip path. */
interface EpubEntries : Closeable {
    fun read(path: String): ByteArray?
}

/** Entries of a file on disk; `java.util.zip` reads stored and deflated entries by name without extracting. */
class ZipFileEntries(file: File) : EpubEntries {
    private val zip = ZipFile(file)

    override fun read(path: String): ByteArray? {
        val entry = zip.getEntry(path) ?: return null
        return zip.getInputStream(entry).use { it.readBytes() }
    }

    override fun close() = zip.close()
}

data class EpubMetadata(
    val title: String?,
    val author: String?,
    val language: String?,
    val identifier: String?,
)

data class EpubSpineItem(val idref: String, val href: String, val linear: Boolean)

/** [href] keeps its `#fragment`; [level] starts at 1. */
data class EpubTocEntry(val title: String, val href: String, val level: Int, val children: List<EpubTocEntry>)

/** One chapter of the list the apps show and store: a linear spine item. [number] is its 1-based position. */
data class EpubChapter(val number: Int, val name: String, val href: String, val volume: String?)

/**
 * The text side of an EPUB: package metadata, spine, table of contents, cover and the chapter list, built from the
 * rules in `contracts/fixtures/novels/README.md`. Every href is a zip path, resolved against the file that holds it
 * with `..` folded and percent-escapes decoded. Pages and images are read by [read] and rendered elsewhere.
 */
class EpubBook private constructor(
    private val entries: EpubEntries,
    val packagePath: String,
    val packageVersion: String?,
    /** `nav`, `ncx` or null when the book has no table of contents. */
    val tocSource: String?,
    val metadata: EpubMetadata,
    val cover: String?,
    val spine: List<EpubSpineItem>,
    val toc: List<EpubTocEntry>,
) : Closeable by entries {

    /** The linear spine items, named after the table of contents (see [EpubChapter]). */
    val chapters: List<EpubChapter> by lazy { buildChapters() }

    /** The bytes of the entry at the zip path [href] (a `#fragment` is ignored), or null. */
    fun read(href: String): ByteArray? = entries.read(href.substringBefore('#'))

    private fun buildChapters(): List<EpubChapter> {
        val flat = ArrayList<Pair<EpubTocEntry, EpubTocEntry>>()
        fun walk(entry: EpubTocEntry, top: EpubTocEntry) {
            flat += entry to top
            entry.children.forEach { walk(it, top) }
        }
        toc.forEach { walk(it, it) }
        return spine.filter { it.linear }.mapIndexed { index, item ->
            val match = flat.firstOrNull { (entry, _) -> entry.href.substringBefore('#') == item.href }
            val name = match?.first?.title?.takeIf { it.isNotBlank() }
                ?: htmlTitle(item.href)
                ?: item.href.substringAfterLast('/').substringBeforeLast('.')
            val volume = match?.let { (entry, top) ->
                when {
                    entry.level > 1 -> top.title
                    entry.children.isNotEmpty() -> entry.title
                    else -> null
                }
            }
            EpubChapter(index + 1, name, item.href, volume)
        }
    }

    private fun htmlTitle(href: String): String? {
        val bytes = entries.read(href) ?: return null
        return Jsoup.parse(bytes.inputStream(), null, "").title().trim().ifEmpty { null }
    }

    companion object {
        fun open(file: File): EpubBook = open(ZipFileEntries(file))

        /** Closes [entries] if the book can't be read. */
        fun open(entries: EpubEntries): EpubBook {
            try {
                return parse(entries)
            } catch (e: Throwable) {
                entries.close()
                throw e
            }
        }

        /** `sha256:<lowercase hex of the whole file>`, the url of a local book. */
        fun sha256Url(file: File): String {
            val digest = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { input ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    digest.update(buffer, 0, read)
                }
            }
            return "sha256:" + digest.digest().joinToString("") { "%02x".format(it) }
        }

        private fun parse(entries: EpubEntries): EpubBook {
            val container = xml(entries.read("META-INF/container.xml") ?: throw EpubException("No container.xml"))
            val rootfiles = container.getElementsByTag("rootfile")
            val packagePath = (
                rootfiles.firstOrNull { it.attr("media-type") == "application/oebps-package+xml" }
                    ?: rootfiles.firstOrNull()
                )?.attr("full-path")?.takeIf { it.isNotEmpty() }
                ?.let { decode(it).removePrefix("/") }
                ?: throw EpubException("container.xml names no package")
            val opf = xml(entries.read(packagePath) ?: throw EpubException("Missing $packagePath"))
            val root = opf.children().firstOrNull { it.localName() == "package" }
                ?: throw EpubException("$packagePath is not a package document")

            val manifest = root.children().firstOrNull { it.localName() == "manifest" }
                ?.children().orEmpty()
                .filter { it.localName() == "item" }
                .associateBy { it.attr("id") }
            fun path(item: Element) = resolve(packagePath, item.attr("href"))

            val metadataElement = root.children().firstOrNull { it.localName() == "metadata" }
            val spine = root.children().firstOrNull { it.localName() == "spine" }
            val spineItems = spine?.children().orEmpty().filter { it.localName() == "itemref" }
                .mapNotNull { ref ->
                    val item = manifest[ref.attr("idref")] ?: return@mapNotNull null
                    EpubSpineItem(ref.attr("idref"), path(item), ref.attr("linear") != "no")
                }

            val navItem = manifest.values.firstOrNull { "nav" in it.attr("properties").split(' ') }
            val ncxItem = spine?.attr("toc")?.let(manifest::get)
                ?: manifest.values.firstOrNull { it.attr("media-type") == "application/x-dtbncx+xml" }
            val navToc = navItem?.let { item -> entries.read(path(item))?.let { parseNav(it, path(item)) } }
            val (toc, source) = when {
                navToc != null -> navToc to "nav"
                ncxItem != null -> entries.read(path(ncxItem))?.let { parseNcx(it, path(ncxItem)) to "ncx" }
                    ?: (emptyList<EpubTocEntry>() to null)
                else -> emptyList<EpubTocEntry>() to null
            }

            val cover = (
                manifest.values.firstOrNull { "cover-image" in it.attr("properties").split(' ') }
                    ?: metadataElement?.children()?.firstOrNull {
                        it.localName() == "meta" && it.attr("name") == "cover"
                    }
                        ?.let { manifest[it.attr("content")] }
                )?.let(::path)

            return EpubBook(
                entries = entries,
                packagePath = packagePath,
                packageVersion = root.attr("version").ifEmpty { null },
                tocSource = if (toc.isEmpty()) null else source,
                metadata = metadataElement?.let { metadata(it, root.attr("unique-identifier")) }
                    ?: EpubMetadata(null, null, null, null),
                cover = cover,
                spine = spineItems,
                toc = toc,
            )
        }

        private fun metadata(element: Element, uniqueIdentifier: String): EpubMetadata {
            val children = element.children()
            fun refined(id: String, property: String): String? = children
                .firstOrNull {
                    it.localName() == "meta" && it.attr("refines") == "#$id" &&
                        it.attr("property") == property
                }
                ?.text()?.trim()
            val titles = children.filter { it.localName() == "title" }
            val title = (
                titles.firstOrNull { it.id().isNotEmpty() && refined(it.id(), "title-type") == "main" }
                    ?: titles.firstOrNull()
                )?.text()?.trim()
            val author = children.filter { it.localName() == "creator" }.firstOrNull { creator ->
                val role = creator.attributes().firstOrNull { it.key.substringAfter(':') == "role" }?.value
                    ?: creator.id().takeIf { it.isNotEmpty() }?.let { refined(it, "role") }
                role == null || role.isEmpty() || role == "aut"
            }?.text()?.trim()
            val identifiers = children.filter { it.localName() == "identifier" }
            val identifier = (
                identifiers.firstOrNull { uniqueIdentifier.isNotEmpty() && it.id() == uniqueIdentifier }
                    ?: identifiers.firstOrNull()
                )?.text()?.trim()
            return EpubMetadata(
                title = title?.ifEmpty { null },
                author = author?.ifEmpty { null },
                language = children.firstOrNull { it.localName() == "language" }?.text()?.trim()?.ifEmpty { null },
                identifier = identifier?.ifEmpty { null },
            )
        }

        private fun parseNav(bytes: ByteArray, navPath: String): List<EpubTocEntry>? {
            val nav = xml(bytes).getAllElements().firstOrNull {
                it.localName() == "nav" &&
                    it.attributes().any { a -> a.key.substringAfter(':') == "type" && "toc" in a.value.split(' ') }
            } ?: return null
            fun list(
                ol: Element,
                level: Int,
            ): List<EpubTocEntry> = ol.children().filter { it.localName() == "li" }.mapNotNull { li ->
                val label =
                    li.children().firstOrNull { it.localName() == "a" || it.localName() == "span" }
                        ?: return@mapNotNull null
                val href = if (label.localName() == "a") resolve(navPath, label.attr("href")) else ""
                val children = li.children().firstOrNull {
                    it.localName() == "ol"
                }?.let { list(it, level + 1) }.orEmpty()
                EpubTocEntry(label.text().trim(), href, level, children)
            }
            return nav.children().firstOrNull { it.localName() == "ol" }?.let { list(it, 1) }.orEmpty()
        }

        private fun parseNcx(bytes: ByteArray, ncxPath: String): List<EpubTocEntry> {
            val navMap = xml(bytes).getAllElements().firstOrNull { it.localName() == "navMap" } ?: return emptyList()
            fun points(parent: Element, level: Int): List<EpubTocEntry> =
                parent.children().filter { it.localName() == "navPoint" }.map { point ->
                    val label = point.children().firstOrNull { it.localName() == "navLabel" }?.text()?.trim().orEmpty()
                    val src = point.children().firstOrNull { it.localName() == "content" }?.attr("src").orEmpty()
                    EpubTocEntry(label, resolve(ncxPath, src), level, points(point, level + 1))
                }
            return points(navMap, 1)
        }

        private fun xml(bytes: ByteArray): Document = Jsoup.parse(bytes.inputStream(), null, "", Parser.xmlParser())

        private fun Element.localName() = tagName().substringAfter(':')

        /** [href] against the directory of the file at [base]; percent-escapes decoded, `..` and `.` folded. */
        internal fun resolve(base: String, href: String): String {
            val fragment = href.substringAfter('#', "").let { if (href.contains('#')) "#$it" else "" }
            val target = decode(href.substringBefore('#'))
            if (target.isEmpty()) return base + fragment
            val parts = ArrayList<String>()
            val start = if (target.startsWith("/")) emptyList() else base.split('/').dropLast(1)
            (start + target.split('/')).forEach { part ->
                when (part) {
                    "", "." -> Unit
                    ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.size - 1)
                    else -> parts += part
                }
            }
            return parts.joinToString("/") + fragment
        }

        private fun decode(text: String): String {
            if ('%' !in text) return text
            val out = ByteArrayOutputStream()
            var i = 0
            while (i < text.length) {
                val escaped = if (text[i] == '%') {
                    text.substring(i + 1, minOf(i + 3, text.length)).takeIf {
                        it.length == 2 &&
                            it.all(Char::isLetterOrDigit)
                    }?.toIntOrNull(16)
                } else {
                    null
                }
                if (escaped != null) {
                    out.write(escaped)
                    i += 3
                } else {
                    val end = if (text[i].isHighSurrogate() && i + 1 < text.length) i + 2 else i + 1
                    out.write(text.substring(i, end).toByteArray())
                    i = end
                }
            }
            return String(out.toByteArray(), Charsets.UTF_8)
        }
    }
}

class EpubException(message: String) : Exception(message)
