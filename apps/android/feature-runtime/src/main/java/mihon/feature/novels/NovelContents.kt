package mihon.feature.novels

import mihon.core.archive.EpubTocEntry
import kotlin.math.roundToInt

/**
 * A book's table of contents for the title page and the reader's Contents sheet: the EPUB's own TOC mapped to the
 * spine chapter rows, with a read state and a word count per entry. The same mapping as desktop's `contents.rs`.
 */
object NovelContents {

    /** Levels deeper than this fold into their parent. */
    const val MAX_LEVEL = 3

    enum class ReadState { READ, CURRENT, UNREAD }

    /** What the TOC needs from a spine chapter row. */
    data class ChapterRef(
        val id: Long,
        /** The EPUB zip path of the spine item (the row's url). */
        val url: String,
        val read: Boolean,
        val progress: Double,
        /** 1-based place in the spine, for the "Section n" fallback. */
        val number: Int,
        /** Words in the item (0 when unknown). */
        val words: Int,
    )

    data class Node(
        val title: String,
        /** The spine chapter the entry opens; null for a heading without a page or a page outside the spine. */
        val chapterId: Long?,
        val href: String,
        val level: Int,
        val words: Int,
        val readState: ReadState,
        /** 0..1 inside the chapter. */
        val progress: Double,
        val children: List<Node>,
        /** The spine number for the "Section n" fallback, else null (the title is the book's own). */
        val section: Int? = null,
    ) {
        /** This node and everything under it, in reading order. */
        fun flatten(): List<Node> = listOf(this) + children.flatMap { it.flatten() }
    }

    /** One line of the Contents list. */
    data class Row(
        val title: String,
        val level: Int,
        val readState: ReadState,
        val progress: Double,
        /** Estimated minutes, when the length is known. */
        val minutes: Int?,
        /** The spine chapter it opens; null for a heading without a page. */
        val chapterId: Long?,
        /** Where the reader is: the first entry that opens [currentId]. */
        val current: Boolean,
        /** The "Section n" fallback's number: shown with the localised word. */
        val section: Int?,
    )

    /**
     * The tree as lines in reading order. A non-blank [query] keeps only the entries whose title holds it. Minutes
     * are the entry's words at [wordsPerMinute], at least 1 for an entry that has words.
     */
    fun rows(nodes: List<Node>, currentId: Long?, wordsPerMinute: Double, query: String = ""): List<Row> {
        var marked = false
        val needle = query.trim().lowercase()
        return nodes.flatMap { it.flatten() }.mapNotNull { node ->
            val isCurrent = !marked && currentId != null && node.chapterId == currentId
            if (isCurrent) marked = true
            if (needle.isNotEmpty() && !node.title.lowercase().contains(needle)) return@mapNotNull null
            Row(
                title = node.title,
                level = node.level,
                readState = node.readState,
                progress = node.progress,
                minutes = if (node.words > 0) {
                    NovelReadingMath.minutes(node.words.toDouble(), wordsPerMinute).roundToInt().coerceAtLeast(1)
                } else {
                    null
                },
                chapterId = node.chapterId,
                current = isCurrent,
                section = node.section,
            )
        }
    }

    private fun stateOf(c: ChapterRef) = when {
        c.read -> ReadState.READ
        c.progress > 0.0 -> ReadState.CURRENT
        else -> ReadState.UNREAD
    }

    private fun withoutFragment(href: String) = href.substringBefore('#')

    /** The tree for a TOC. A file that several entries point at counts its words once (the first entry). */
    fun fromToc(toc: List<EpubTocEntry>, chapters: List<ChapterRef>): List<Node> {
        val counted = mutableSetOf<String>()
        return toc.map { node(it, chapters, counted, 1) }
    }

    private fun node(entry: EpubTocEntry, chapters: List<ChapterRef>, counted: MutableSet<String>, level: Int): Node {
        val file = withoutFragment(entry.href)
        val chapter = if (file.isEmpty()) null else chapters.firstOrNull { it.url == file }
        val first = chapter != null && counted.add(file)
        val children = if (level >= MAX_LEVEL) {
            emptyList()
        } else {
            entry.children.map { node(it, chapters, counted, level + 1) }
        }
        val state: ReadState
        val progress: Double
        val words: Int
        if (chapter != null) {
            state = stateOf(chapter)
            progress = chapter.progress.coerceIn(0.0, 1.0)
            words = if (first) chapter.words else 0
        } else {
            state = when {
                children.isNotEmpty() && children.all { it.readState == ReadState.READ } -> ReadState.READ
                children.any { it.readState == ReadState.CURRENT } -> ReadState.CURRENT
                else -> ReadState.UNREAD
            }
            progress = 0.0
            // A heading with no page of its own is as long as what it holds.
            words = children.sumOf { it.words }
        }
        return Node(entry.title, chapter?.id, entry.href, level, words, state, progress, children)
    }

    /** A book without a TOC: the spine, "Section n". */
    fun fromSpine(chapters: List<ChapterRef>): List<Node> = chapters.map {
        Node(
            title = "Section ${it.number}",
            chapterId = it.id,
            href = it.url,
            level = 1,
            words = it.words,
            readState = stateOf(it),
            progress = it.progress.coerceIn(0.0, 1.0),
            children = emptyList(),
            section = it.number,
        )
    }

    /** The TOC when it has entries, else the spine. */
    fun build(toc: List<EpubTocEntry>, chapters: List<ChapterRef>): List<Node> =
        if (toc.isEmpty()) fromSpine(chapters) else fromToc(toc, chapters)

    /** Whole-book position of a chapter (words laid end to end), for the reader's scrubber. */
    data class Segment(val id: Long, val name: String, val start: Double, val end: Double)

    /** Lays chapters end to end by [weight] (words; a chapter of unknown length gets [fallback]). */
    fun segments(
        chapters: List<Pair<Long, String>>,
        weight: (Long) -> Int?,
        fallback: Int,
    ): List<Segment> {
        val w = chapters.map { (id, _) -> weight(id)?.takeIf { it > 0 } ?: fallback }
        val total = w.sum().toDouble().takeIf { it > 0 } ?: 1.0
        var at = 0
        return chapters.mapIndexed { i, (id, name) ->
            val start = at / total
            at += w[i]
            Segment(id, name, start, at / total)
        }
    }

    /** The whole-book position of [inChapter] (0..1) in chapter [id]; 0 when the chapter is not in the list. */
    fun toBook(segments: List<Segment>, id: Long, inChapter: Double): Double {
        val s = segments.firstOrNull { it.id == id } ?: return 0.0
        return s.start + (s.end - s.start) * inChapter.coerceIn(0.0, 1.0)
    }

    /** The chapter at a whole-book position and the position inside it. */
    fun fromBook(segments: List<Segment>, value: Double): Pair<Segment, Double>? {
        if (segments.isEmpty()) return null
        val p = value.coerceIn(0.0, 1.0)
        val i = segments.indexOfFirst { p < it.end }.let { if (it < 0) segments.lastIndex else it }
        val segment = segments[i]
        val span = segment.end - segment.start
        return segment to if (span > 0) ((p - segment.start) / span).coerceIn(0.0, 1.0) else 0.0
    }

    /** Tick positions between chapters (not the ends), thinned so that none is closer than [min] to the last. */
    fun ticks(segments: List<Segment>, min: Double = 0.006): List<Double> {
        val out = mutableListOf<Double>()
        for (s in segments.drop(1)) if (out.isEmpty() || s.start - out.last() >= min) out += s.start
        return out
    }
}
