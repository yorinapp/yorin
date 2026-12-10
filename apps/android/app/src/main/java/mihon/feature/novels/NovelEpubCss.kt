package mihon.feature.novels

import org.jsoup.Jsoup
import java.net.URLDecoder

/** An EPUB chapter's own stylesheets, handed to the reader as `open.css` for the "publisher styles" setting. */
object NovelEpubCss {
    private const val MAX_CHARS = 400_000

    /** The linked stylesheets of the chapter at zip path [chapterPath], then its `<style>` blocks; null when none. */
    fun collect(html: String, chapterPath: String, read: (String) -> ByteArray?): String? {
        val document = Jsoup.parse(html)
        val linked = document.select("link[href]").filter {
            it.attr("rel").lowercase().split(' ').contains("stylesheet")
        }.mapNotNull { link ->
            val path = resolve(chapterPath, link.attr("href")) ?: return@mapNotNull null
            read(path)?.toString(Charsets.UTF_8)
        }
        val inline = document.select("style").map { it.data() }
        val css = (linked + inline).filter { it.isNotBlank() }.joinToString("\n")
        return css.take(MAX_CHARS).ifBlank { null }
    }

    /** [href] against the folder of [from], `..` folded and percent-escapes decoded; null for URLs and escapes out. */
    fun resolve(from: String, href: String): String? {
        val target = href.substringBefore('#').substringBefore('?')
        if (target.isEmpty() || target.contains("://") || target.startsWith("data:")) return null
        val decoded = runCatching { URLDecoder.decode(target.replace("+", "%2B"), "UTF-8") }.getOrNull() ?: return null
        val parts = ArrayDeque<String>()
        val base = if (decoded.startsWith("/")) emptyList() else from.substringBeforeLast('/', "").split('/')
        (base + decoded.split('/')).forEach {
            when (it) {
                "", "." -> Unit
                ".." -> if (parts.isEmpty()) return null else parts.removeLast()
                else -> parts.addLast(it)
            }
        }
        return parts.joinToString("/")
    }
}
