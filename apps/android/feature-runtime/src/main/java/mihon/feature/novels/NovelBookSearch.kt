package mihon.feature.novels

import org.jsoup.Jsoup
import java.text.Normalizer

/**
 * Search across chapters. The reader marks the matches of the open chapter itself (`search` message); this finds them
 * in chapters it has not opened, with the reader's rules (`shared/novel-reader/src/search.ts`): plain, case- and
 * accent-insensitive, curly quotes equal to straight ones, a match never spans two blocks. A hit knows its ordinal in
 * its chapter, so opening it sends `search` and steps to that match.
 */
object NovelBookSearch {

    const val MIN_QUERY = 2

    /** Most hits listed per chapter (the page still marks them all). */
    const val MAX_HITS_PER_CHAPTER = 60

    data class Hit(val ordinal: Int, val before: String, val hit: String, val after: String)

    data class ChapterHits(val chapterId: Long, val name: String, val hits: List<Hit>)

    /** A chapter that can be searched. */
    data class Chapter(val id: Long, val name: String, val downloaded: Boolean)

    fun valid(query: String) = query.trim().length >= MIN_QUERY

    /** Chapters that can be searched: all of a book, the downloaded ones (and [openId]) of a web novel. */
    fun scope(chapters: List<Chapter>, all: Boolean, openId: Long?): List<Chapter> =
        if (all) chapters else chapters.filter { it.downloaded || it.id == openId }

    private val BLOCKS = "p, h1, h2, h3, h4, h5, h6, li, blockquote, tr, pre, dd, dt, div, td, th"

    /** The text of each block of a chapter, in reading order (the innermost block elements only). */
    fun blocks(html: String): List<String> {
        val body = Jsoup.parse(html).body()
        val out = mutableListOf<String>()
        for (element in body.select(BLOCKS)) {
            // `select` includes the element itself: more than one means it holds blocks of its own.
            if (element.select(BLOCKS).size > 1) continue
            val text = element.text().trim()
            if (text.isNotEmpty()) out += text
        }
        return out
    }

    private val QUOTES = mapOf('’' to '\'', '‘' to '\'', '“' to '"', '”' to '"')

    /** Lower case and accent stripped one code point at a time; a character that would change length stays as is. */
    fun fold(text: String): String {
        val out = StringBuilder()
        val nfc = Normalizer.normalize(text, Normalizer.Form.NFC)
        var i = 0
        while (i < nfc.length) {
            val cp = nfc.codePointAt(i)
            val ch = String(Character.toChars(cp))
            i += ch.length
            val mapped = if (ch.length == 1) QUOTES[ch[0]]?.toString() ?: ch else ch
            val decomposed = Normalizer.normalize(mapped, Normalizer.Form.NFD)
            val firstCp = decomposed.codePointAt(0)
            val rest = decomposed.substring(Character.charCount(firstCp))
            val base = if (rest.isNotEmpty() && rest.all { Character.getType(it).let { t -> isMark(t) } } &&
                !isMark(Character.getType(firstCp))
            ) {
                String(Character.toChars(firstCp))
            } else {
                mapped
            }
            val lower = base.lowercase()
            out.append(if (lower.length == base.length) lower else base)
        }
        return out.toString()
    }

    private fun isMark(type: Int) = type == Character.NON_SPACING_MARK.toInt() ||
        type == Character.COMBINING_SPACING_MARK.toInt() || type == Character.ENCLOSING_MARK.toInt()

    /** Every non-overlapping match of [query] in [blocks]: its block text and the match range. */
    fun matches(blocks: List<String>, query: String, max: Int = Int.MAX_VALUE): List<Triple<String, Int, Int>> {
        val q = fold(query.trim().replace(Regex("\\s+"), " "))
        if (q.length < MIN_QUERY) return emptyList()
        val out = mutableListOf<Triple<String, Int, Int>>()
        for (block in blocks) {
            val hay = fold(block)
            // Lengths line up for the characters fold changes; anything else is skipped, as the reader does.
            if (hay.length != block.length) continue
            var at = hay.indexOf(q)
            while (at >= 0) {
                out += Triple(block, at, at + q.length)
                if (out.size >= max) return out
                at = hay.indexOf(q, at + q.length)
            }
        }
        return out
    }

    /** The hits of a chapter's HTML, with a line of context each. */
    fun hits(html: String, query: String): List<Hit> =
        matches(blocks(html), query, MAX_HITS_PER_CHAPTER).mapIndexed { ordinal, (text, start, end) ->
            snippet(text, start, end).let { (before, hit, after) -> Hit(ordinal, before, hit, after) }
        }

    /** A line of context around a match: up to [around] characters each side, cut at word edges, with ellipses. */
    fun snippet(text: String, start: Int, end: Int, around: Int = 48): Triple<String, String, String> {
        var from = maxOf(0, start - around)
        var to = minOf(text.length, end + around)
        if (from > 0) {
            val space = text.indexOf(' ', from)
            if (space in 0 until start) from = space + 1
        }
        if (to < text.length) {
            val space = text.lastIndexOf(' ', to)
            if (space > end) to = space
        }
        val collapse = Regex("\\s+")
        return Triple(
            (if (from > 0) "…" else "") + text.substring(from, start).replace(collapse, " "),
            text.substring(start, end),
            text.substring(end, to).replace(collapse, " ") + if (to < text.length) "…" else "",
        )
    }
}
