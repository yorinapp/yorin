package yorin.core.translation

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** The fields of a shared-reader block (`shared/novel-reader`, `sanitize.ts`) the translator needs. */
data class TranslationBookBlock(val index: Int, val tag: String, val text: String, val html: String)

/** One entry per block; [segment] is null for images, rules and empty blocks (they stay as they are). */
data class TranslationBookSegment(val index: Int, val segment: TranslationSegment?)

/** Novel blocks to segments and the "translate ahead" window (README, "Books"). */
object TranslationBooks {
    const val DEFAULT_AHEAD = 3

    private fun translatable(b: TranslationBookBlock) =
        b.tag != "img" && b.tag != "hr" && TranslationText.trim(b.text).isNotEmpty()

    fun segments(blocks: List<TranslationBookBlock>): List<TranslationBookSegment> = blocks.map { b ->
        val s = if (translatable(b)) TranslationSegments.protect(b.html, TranslationFormat.HTML) else null
        TranslationBookSegment(b.index, s?.takeIf { it.text.isNotEmpty() })
    }

    /** The blocks to translate now: the current one and [k] ahead, minus those already [done]. */
    fun aheadWindow(blocks: List<TranslationBookBlock>, position: Int, done: Set<Int>, k: Int): List<Int> =
        blocks.filter { translatable(it) && it.index >= position }.take(1 + k).map { it.index }.filter { it !in done }
}

/** An OCR line box, normalised 0…1 with the origin top left. */
data class TranslationOcrLine(
    val x: Double,
    val y: Double,
    val w: Double,
    val h: Double,
    val text: String,
    val confidence: Double,
)

data class TranslationPage(val width: Double, val height: Double, val lines: List<TranslationOcrLine>)

/** `manga` reads right to left, `comic` left to right, `webtoon` top to bottom. */
enum class TranslationReadingMode { MANGA, COMIC, WEBTOON }

data class TranslationBalloon(
    /** 1… in reading order. */
    val id: Int,
    val x: Double,
    val y: Double,
    val w: Double,
    val h: Double,
    /** Indices into [TranslationPage.lines], in reading order inside the balloon. */
    val lines: List<Int>,
    val text: String,
    val vertical: Boolean,
)

/** A rectangle, origin top left (page pixels or normalised, as the caller uses it). */
data class TranslationBox(val x: Double, val y: Double, val w: Double, val h: Double) {
    val maxX get() = x + w
    val maxY get() = y + h
    val midX get() = x + w / 2
    val midY get() = y + h / 2
    val area get() = max(0.0, w) * max(0.0, h)

    fun overlap(o: TranslationBox) =
        max(0.0, min(maxX, o.maxX) - max(x, o.x)) * max(0.0, min(maxY, o.maxY) - max(y, o.y))

    fun contains(px: Double, py: Double) = px >= x && px <= maxX && py >= y && py <= maxY
}

/** The size and lines `fitBlock` chose; [overflow]: even the smallest size did not fit, the caller clips. */
data class TranslationBlockFit(val size: Double, val lines: List<String>, val overflow: Boolean)

data class TranslationFitInput(
    val width: Double,
    val height: Double,
    val text: String,
    val charWidthRatio: Double,
    val lineHeight: Double,
    val padding: Double,
    val minSize: Int,
    val maxSize: Int,
)

data class TranslationFitResult(val fontSize: Int, val lines: List<String>, val overflow: Boolean, val rtl: Boolean)

/** Manga and comic pages: OCR lines to balloons in reading order, and lettering fit (README, "Manga and comics"). */
object TranslationManga {
    const val DEFAULT_MIN_CONFIDENCE = 0.5
    const val DEFAULT_GAP_FACTOR = 1.0

    fun isCjk(c: Int): Boolean =
        c in 0x3000..0x30FF || c in 0x3400..0x4DBF || c in 0x4E00..0x9FFF || c in 0xFF00..0xFFEF

    fun isRtl(c: Int): Boolean = c in 0x0590..0x08FF || c in 0xFB1D..0xFDFF || c in 0xFE70..0xFEFE

    private class Line(val i: Int, val l: TranslationOcrLine)

    fun balloons(
        page: TranslationPage,
        mode: TranslationReadingMode,
        minConfidence: Double = DEFAULT_MIN_CONFIDENCE,
        gapFactor: Double = DEFAULT_GAP_FACTOR,
    ): List<TranslationBalloon> {
        val pw = page.width
        val ph = page.height
        val lines = page.lines.withIndex()
            .filter { it.value.confidence >= minConfidence && TranslationText.trim(it.value.text).isNotEmpty() }
            .map { Line(it.index, it.value) }
        val n = lines.size
        fun thick(l: TranslationOcrLine) = min(l.w * pw, l.h * ph)
        val par = IntArray(n) { it }
        fun find(x0: Int): Int {
            var x = x0
            while (par[x] != x) {
                par[x] = par[par[x]]
                x = par[x]
            }
            return x
        }
        for (a in 0 until n) {
            for (b in a + 1 until n) {
                val la = lines[a].l
                val lb = lines[b].l
                val dx = max(0.0, max(la.x * pw, lb.x * pw) - min((la.x + la.w) * pw, (lb.x + lb.w) * pw))
                val dy = max(0.0, max(la.y * ph, lb.y * ph) - min((la.y + la.h) * ph, (lb.y + lb.h) * ph))
                val t = gapFactor * min(thick(la), thick(lb))
                if (dx <= t && dy <= t) {
                    val ra = find(a)
                    val rb = find(b)
                    if (ra != rb) par[max(ra, rb)] = min(ra, rb)
                }
            }
        }
        val groups = LinkedHashMap<Int, MutableList<Line>>()
        for (k in 0 until n) groups.getOrPut(find(k)) { ArrayList() }.add(lines[k])
        return inReadingOrder(groups.values.map { g -> block(g.map { it.i to it.l }, pw, ph) }, mode)
    }

    /** One balloon from its lines (page line index and line): reading order inside, joined text and bounds. */
    fun block(group: List<Pair<Int, TranslationOcrLine>>, pw: Double, ph: Double): TranslationBalloon {
        val g0 = group.map { Line(it.first, it.second) }
        val vertical = g0.count { it.l.h * ph > it.l.w * pw } * 2 > g0.size
        val g = if (vertical) {
            g0.sortedWith(compareBy<Line>({ -(it.l.x + it.l.w / 2) }, { it.l.y }, { it.i }))
        } else {
            g0.sortedWith(compareBy<Line>({ it.l.y }, { it.l.x + it.l.w / 2 }, { it.i }))
        }
        val text = StringBuilder()
        for (x in g) {
            val t = TranslationText.trim(x.l.text)
            if (text.isNotEmpty()) {
                val prev = Character.codePointBefore(text, text.length)
                if (!(isCjk(prev) && isCjk(t.codePointAt(0)))) text.append(' ')
            }
            text.append(t)
        }
        val x0 = g.minOf { it.l.x }
        val y0 = g.minOf { it.l.y }
        val x1 = g.maxOf { it.l.x + it.l.w }
        val y1 = g.maxOf { it.l.y + it.l.h }
        return TranslationBalloon(0, x0, y0, x1 - x0, y1 - y0, g.map { it.i }, text.toString(), vertical)
    }

    /** Balloons sorted top to bottom, rows right to left (manga) or left to right (comic); ids 1… in that order. */
    fun inReadingOrder(balloons: List<TranslationBalloon>, mode: TranslationReadingMode): List<TranslationBalloon> {
        fun cx(b: TranslationBalloon) = b.x + b.w / 2
        var out = balloons.sortedWith(compareBy<TranslationBalloon>({ it.y }, { cx(it) }))
        if (mode != TranslationReadingMode.WEBTOON) {
            val rows = ArrayList<MutableList<TranslationBalloon>>()
            for (b in out) {
                val first = rows.lastOrNull()?.first()
                if (first != null && b.y < first.y + first.h / 2) rows.last().add(b) else rows += mutableListOf(b)
            }
            out = rows.flatMap { row ->
                if (mode == TranslationReadingMode.MANGA) row.sortedByDescending { cx(it) } else row.sortedBy { cx(it) }
            }
        }
        return out.mapIndexed { k, b -> b.copy(id = k + 1) }
    }

    /**
     * A flood with too few measurable ring pixels counts as plain unless it lies within the text box grown 0.25 line
     * heights plus 3 px (its rect holds about 3 px of outline per side): outlined letters wall in their own text box,
     * and that is no balloon (item 22b).
     */
    fun isWalledInText(text: TranslationBox, flood: TranslationBox, lineHeight: Double): Boolean {
        val d = 0.25 * lineHeight + 3
        return flood.x >= text.x - d && flood.y >= text.y - d && flood.maxX <= text.maxX + d &&
            flood.maxY <= text.maxY + d
    }

    /** Lines of one caption: heights within 30%, at most this many line heights apart. */
    const val BLOCK_HEIGHT_TOLERANCE = 0.3
    const val BLOCK_GAP = 1.2
    const val BLOCK_ALIGN = 0.2
    const val FREE_TEXT_GROWTH = 0.15
    const val CAPTION_INSET = 0.25
    const val MIN_SIZE_SHARE = 0.45

    private fun hasLetters(s: String) = s.codePoints().anyMatch { Character.isLetterOrDigit(it) }

    /**
     * Whether line [b] (below) carries on the paragraph of line [a] (above), in page pixels: similar height (lines
     * with no letters or digits, such as "…", skip that test), a vertical gap under 1.2 line heights, and centres,
     * left edges or spans that line up. Two lines whose edges both jump the same way (item 13b) never do.
     */
    fun continuesBlock(a: TranslationBox, aText: String, b: TranslationBox, bText: String): Boolean {
        val ha = a.h
        val hb = b.h
        if (ha <= 0 || hb <= 0 || a.w <= 0 || b.w <= 0) return false
        if (hasLetters(aText) && hasLetters(bText) && abs(ha - hb) > BLOCK_HEIGHT_TOLERANCE * max(ha, hb)) return false
        val gap = b.y - a.maxY
        if (gap > BLOCK_GAP * max(ha, hb) || gap < -0.5 * min(ha, hb)) return false
        val wide = max(a.w, b.w)
        val left = b.x - a.x
        val right = b.maxX - a.maxX
        if ((left > 0.15 * wide && right > 0.15 * wide) || (left < -0.15 * wide && right < -0.15 * wide)) return false
        val centred = abs(b.midX - a.midX) <= BLOCK_ALIGN * wide
        val leftAligned = abs(left) <= BLOCK_ALIGN * wide
        val spans = min(a.maxX, b.maxX) - max(a.x, b.x) >= 0.5 * min(a.w, b.w)
        return centred || leftAligned || spans
    }

    /** Both lines have no region, their regions overlap by over half of the smaller, or one's centre is in the other. */
    fun sameRegion(a: TranslationBox, ra: TranslationBox?, b: TranslationBox, rb: TranslationBox?): Boolean = when {
        ra == null && rb == null -> true
        ra != null && rb != null -> ra.overlap(rb) > 0.5 * min(ra.area, rb.area)
        ra != null -> ra.contains(b.midX, b.midY)
        else -> rb!!.contains(a.midX, a.midY)
    }

    /**
     * Joins blocks that are one caption split by the OCR (item 18). [regions] are per page line index, normalised
     * like the lines. Vertical (CJK column) blocks are left alone; unchanged input keeps its ids.
     */
    fun mergeBlocks(
        balloons: List<TranslationBalloon>,
        page: TranslationPage,
        regions: Map<Int, TranslationBox>,
        mode: TranslationReadingMode,
    ): List<TranslationBalloon> {
        val pw = page.width
        val ph = page.height
        fun px(i: Int): TranslationBox {
            val l = page.lines[i]
            return TranslationBox(l.x * pw, l.y * ph, l.w * pw, l.h * ph)
        }
        fun region(i: Int) = regions[i]?.let { TranslationBox(it.x * pw, it.y * ph, it.w * pw, it.h * ph) }
        val blocks = balloons.toMutableList()
        var merged = false
        var changed = true
        while (changed) {
            changed = false
            search@ for (i in blocks.indices) {
                for (j in blocks.indices) {
                    if (i == j || blocks[i].vertical || blocks[j].vertical) continue
                    val upper = blocks[i]
                    val lower = blocks[j]
                    if (!(upper.y < lower.y || (upper.y == lower.y && i < j))) continue
                    val valid = { k: Int -> k in page.lines.indices }
                    val a = upper.lines.filter(valid).maxByOrNull { px(it).maxY } ?: continue
                    val b = lower.lines.filter(valid).minByOrNull { px(it).y } ?: continue
                    if (!continuesBlock(px(a), page.lines[a].text, px(b), page.lines[b].text)) continue
                    if (!sameRegion(px(a), region(a), px(b), region(b))) continue
                    val all = (upper.lines + lower.lines).filter(valid).map { it to page.lines[it] }
                    blocks[i] = block(all, pw, ph)
                    blocks.removeAt(j)
                    merged = true
                    changed = true
                    break@search
                }
            }
        }
        return if (merged) inReadingOrder(blocks, mode) else balloons
    }

    /**
     * Where a block on a box, tone or art is lettered (item 19): the caption box inset by a quarter line height,
     * never smaller than the text itself inside it; with no box, the text's own box grown by 15%.
     */
    fun letteringRoom(text: TranslationBox, caption: TranslationBox?, lineHeight: Double): TranslationBox {
        if (caption == null) {
            val gw = text.w * FREE_TEXT_GROWTH
            val gh = text.h * FREE_TEXT_GROWTH
            return TranslationBox(text.x - gw / 2, text.y - gh / 2, text.w + gw, text.h + gh)
        }
        val d = max(2.0, CAPTION_INSET * lineHeight)
        val ix = caption.x + d
        val iy = caption.y + d
        val iMaxX = ix + max(0.0, caption.w - 2 * d)
        val iMaxY = iy + max(0.0, caption.h - 2 * d)
        val x0 = max(caption.x, min(ix, text.x))
        val y0 = max(caption.y, min(iy, text.y))
        val x1 = min(caption.maxX, max(iMaxX, text.maxX))
        val y1 = min(caption.maxY, max(iMaxY, text.maxY))
        return TranslationBox(x0, y0, max(0.0, x1 - x0), max(0.0, y1 - y0))
    }

    /**
     * One size for the whole block (items 19, 21): start at the original line height (or [fixedSize]), wrap by the
     * real width (`measure(line, size)`), and shrink 3% at a time, re-wrapping, until the lines fit [width] x
     * [height] at [spacing] x size each. Never below 0.45 x the original line height: then `overflow`.
     */
    fun fitBlock(
        text: String,
        width: Double,
        height: Double,
        lineHeight: Double,
        fixedSize: Double? = null,
        spacing: Double = 1.12,
        measure: (String, Double) -> Double,
    ): TranslationBlockFit {
        val target = max(1.0, fixedSize ?: lineHeight)
        val smallest = min(target, max(1.0, MIN_SIZE_SHARE * lineHeight))
        var size = target
        while (true) {
            val lines = wrapMeasured(text, width, size, measure)
            if (lines != null && lines.size * size * spacing <= height + 1e-9) {
                return TranslationBlockFit(size, lines, false)
            }
            if (size <= smallest) break
            size = max(smallest, size - max(0.5, size * 0.03))
        }
        return TranslationBlockFit(
            smallest,
            wrapMeasured(text, width, smallest, measure, cut = true) ?: listOf(text),
            true,
        )
    }

    /** Greedy wrap by measured width; null when a word is wider than the line (unless [cut]). CJK breaks anywhere. */
    fun wrapMeasured(
        text: String,
        width: Double,
        size: Double,
        measure: (String, Double) -> Double,
        cut: Boolean = false,
    ): List<String>? {
        val out = ArrayList<String>()
        for (raw in text.split("\n")) {
            val para = TranslationText.trim(raw)
            if (para.isEmpty()) continue
            val cjk = ' ' !in para && para.codePoints().anyMatch(::isCjk)
            val words = if (cjk) {
                para.codePoints().toArray().map { String(Character.toChars(it)) }
            } else {
                para.split(' ').filter { it.isNotEmpty() }
            }
            val joiner = if (cjk) "" else " "
            var current = ""
            for (word in words) {
                val candidate = if (current.isEmpty()) word else current + joiner + word
                if (measure(candidate, size) <= width + 1e-9) {
                    current = candidate
                    continue
                }
                if (current.isNotEmpty()) out += current
                if (measure(word, size) > width + 1e-9 && !cut) return null
                current = word
            }
            if (current.isNotEmpty()) out += current
        }
        return out
    }

    /** Greedy word wrap at [maxChars] code points; words longer than that are cut. */
    fun wrap(text: String, maxChars: Int): List<String> {
        val lines = ArrayList<String>()
        for (raw in text.split("\n")) {
            val para = TranslationText.trim(raw)
            if (para.isEmpty()) continue
            val words = if (' ' in para) para.split(' ').filter { it.isNotEmpty() } else listOf(para)
            var cur = IntArray(0)
            for (word in words) {
                var w = word.codePoints().toArray()
                if (w.size > maxChars) {
                    if (cur.isNotEmpty()) lines += TranslationText.string(cur)
                    while (w.size > maxChars) {
                        lines += TranslationText.string(w, 0, maxChars)
                        w = w.copyOfRange(maxChars, w.size)
                    }
                    cur = w
                    continue
                }
                cur = when {
                    cur.isEmpty() -> w
                    cur.size + 1 + w.size <= maxChars -> cur + ' '.code + w
                    else -> {
                        lines += TranslationText.string(cur)
                        w
                    }
                }
            }
            if (cur.isNotEmpty()) lines += TranslationText.string(cur)
        }
        return lines
    }

    fun fitText(c: TranslationFitInput): TranslationFitResult {
        val iw = c.width * (1 - 2 * c.padding)
        val ih = c.height * (1 - 2 * c.padding)
        val rtl = c.text.codePoints().anyMatch(::isRtl)
        fun maxChars(size: Int) = floor(iw / (size * c.charWidthRatio) + 1e-9)
        var size = c.maxSize
        while (size >= c.minSize) {
            val m = maxChars(size)
            if (m >= 1) {
                val lines = wrap(c.text, m.toInt())
                if (lines.size.toDouble() * size * c.lineHeight <= ih + 1e-9) {
                    return TranslationFitResult(size, lines, false, rtl)
                }
            }
            size--
        }
        val m = max(1.0, maxChars(c.minSize)).toInt()
        return TranslationFitResult(c.minSize, wrap(c.text, m), true, rtl)
    }
}
