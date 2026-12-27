package mihon.feature.translation.manga

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.graphics.RectF
import yorin.core.translation.TranslationBox
import yorin.core.translation.TranslationManga
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Text on screentone (halftone dots, as in most scanned manga narration): finds the caption box around it, reads the
 * letters' colours without the dots, and covers them with the tone's own flat colour instead of smearing the dots
 * into streaks (lettering items 19 and 20).
 */
object MangaTone {
    /** Halftone: pixels differ from their blurred surroundings by this much on average (flat colour and paper do not). */
    private const val TEXTURE_THRESHOLD = 0.06

    private class Rgb(val r: Double, val g: Double, val b: Double) {
        val luma get() = 0.299 * r + 0.587 * g + 0.114 * b
    }

    /** Luma per pixel (0..1) and its box blur of radius [r], from integral images of the three channels. */
    private class Field(px: MangaInk.Pixels, val r: Int) {
        val w = px.w
        val h = px.h
        val raw = DoubleArray(w * h) { px.lumaAt(it) }
        private val sums = Array(3) { IntArray((w + 1) * (h + 1)) }
        val blur: DoubleArray

        init {
            val iw = w + 1
            for (y in 0 until h) {
                val row = IntArray(3)
                for (x in 0 until w) {
                    val c = px.data[y * w + x]
                    row[0] += Color.red(c)
                    row[1] += Color.green(c)
                    row[2] += Color.blue(c)
                    for (k in 0 until 3) sums[k][(y + 1) * iw + x + 1] = sums[k][y * iw + x + 1] + row[k]
                }
            }
            blur = DoubleArray(w * h) { color(it % w, it / w).luma }
        }

        fun color(x: Int, y: Int): Rgb {
            val x0 = max(0, x - r)
            val y0 = max(0, y - r)
            val x1 = min(w, x + r + 1)
            val y1 = min(h, y + r + 1)
            val iw = w + 1
            val n = max(1, (x1 - x0) * (y1 - y0)) * 255.0
            fun s(k: Int) =
                (sums[k][y1 * iw + x1] - sums[k][y0 * iw + x1] - sums[k][y1 * iw + x0] + sums[k][y0 * iw + x0]) / n
            return Rgb(s(0), s(1), s(2))
        }
    }

    /** The page region with the letters covered ([patch] holds only the covered pixels), and the letters' look. */
    class Cover(val patch: Bitmap, val rect: Rect, val look: MangaInk.Look?, val background: Int)

    private fun radius(lineHeight: Float) = (lineHeight * 0.12f).roundToInt().coerceIn(2, 6)

    private fun median(v: List<Double>): Double = if (v.isEmpty()) 0.0 else v.sorted()[v.size / 2]

    private fun mask(rects: List<RectF>, grow: Float, window: Rect, w: Int, h: Int): BooleanArray {
        val m = BooleanArray(w * h)
        for (r in rects) {
            val y0 = max(0, floor(r.top - grow - window.top).toInt())
            val y1 = min(h, ceil(r.bottom + grow - window.top).toInt())
            val x0 = max(0, floor(r.left - grow - window.left).toInt())
            val x1 = min(w, ceil(r.right + grow - window.left).toInt())
            for (y in y0 until y1) for (x in x0 until x1) m[y * w + x] = true
        }
        return m
    }

    private fun box(r: RectF) = TranslationBox(
        r.left.toDouble(),
        r.top.toDouble(),
        r.width().toDouble(),
        r.height().toDouble(),
    )

    private fun grown(r: RectF, d: Float) = RectF(r.left - d, r.top - d, r.right + d, r.bottom + d)

    /** Whether the text's surroundings (a ring one line height wide, other text left out) are screentone. */
    fun textured(page: Bitmap, text: RectF, lineHeight: Float, obstacles: List<RectF>): Boolean {
        val px = MangaInk.load(page, grown(text, lineHeight)) ?: return false
        val field = Field(px, radius(lineHeight))
        val skip = mask(obstacles + text, lineHeight * 0.2f, px.rect, px.w, px.h)
        var total = 0.0
        var n = 0
        for (i in 0 until px.w * px.h) {
            if (skip[i]) continue
            total += abs(field.raw[i] - field.blur[i])
            n++
        }
        return n >= 40 && total / n >= TEXTURE_THRESHOLD
    }

    /**
     * The median |pixel luma - blurred luma| in a ring [ringWidth] (default a line height) wide around [text], other
     * text left out; high only when most pixels are dots, not for a few letters' edges. With a [shape] only pixels
     * well inside it count, so the blur never reaches its outline. Null when fewer than 40 pixels are left.
     */
    private fun typical(
        page: Bitmap,
        text: RectF,
        lineHeight: Float,
        obstacles: List<RectF>,
        within: RectF? = null,
        shape: ((Float, Float) -> Boolean)? = null,
        ringWidth: Float = lineHeight,
    ): Double? {
        val window = grown(text, ringWidth)
        if (within != null && !window.intersect(within)) return null
        val px = MangaInk.load(page, window) ?: return null
        val field = Field(px, radius(lineHeight))
        val skip = mask(obstacles + text, lineHeight * 0.2f, px.rect, px.w, px.h)
        val r = (field.r + 1).toFloat()
        val deviations = ArrayList<Double>()
        for (i in 0 until px.w * px.h) {
            if (skip[i]) continue
            if (shape != null) {
                val x = px.rect.left + i % px.w + 0.5f
                val y = px.rect.top + i / px.w + 0.5f
                if (!shape(x, y) || !shape(x - r, y) || !shape(x + r, y) || !shape(x, y - r) || !shape(x, y + r)) {
                    continue
                }
            }
            deviations += abs(field.raw[i] - field.blur[i])
        }
        return if (deviations.size >= 40) median(deviations) else null
    }

    /**
     * A closed balloon is plain inside: the median texture under 0.01 in a ring of min(line height, 16 px) around the
     * text, inside it and away from its outline. A "balloon" flooded in screentone or shading is not one.
     */
    fun plainInside(
        page: Bitmap,
        text: RectF,
        lineHeight: Float,
        obstacles: List<RectF>,
        balloon: RectF,
        shape: (Float, Float) -> Boolean,
    ): Boolean {
        val typical = typical(page, text, lineHeight, obstacles, balloon, shape, min(lineHeight, 16f))
        // Too few pixels to measure counts as plain, except a flood hugging the text: outlined letters on tone wall in
        // their own box, a few pixels bigger than the text.
        if (typical == null) {
            return !TranslationManga.isWalledInText(box(text), box(balloon), lineHeight.toDouble())
        }
        return typical < 0.01
    }

    /**
     * Smooth surroundings (paper, flat colour, soft gradients): the median texture in a ring a line height wide is
     * under 0.01. Text anywhere else is covered with a flat patch, never repaired pixel by pixel.
     */
    fun smooth(page: Bitmap, text: RectF, lineHeight: Float, obstacles: List<RectF>): Boolean =
        (typical(page, text, lineHeight, obstacles) ?: 0.0) < 0.01

    /**
     * The flat patch over text on tone or art when there is no caption box: the block's box grown 0.3 line heights,
     * then grown to hold every dark (luma < 0.35) or light (> 0.85) letter-sized blob (at most 1.2 line heights each
     * way) touching its edge band, at most a line height further per side. Its colour is the median blurred colour
     * of a 0.3 line height ring around it (other text left out).
     */
    fun patch(page: Bitmap, lines: List<RectF>, lineHeight: Float, obstacles: List<RectF>): Pair<RectF, Int>? {
        val bounds = RectF(0f, 0f, page.width.toFloat(), page.height.toFloat())
        val text = RectF(lines[0]).apply { lines.forEach { union(it) } }
        val rect = grown(text, lineHeight * 0.3f).also { it.intersect(bounds) }
        val limit = grown(rect, lineHeight).also { it.intersect(bounds) }
        val px = MangaInk.load(page, grown(limit, lineHeight)) ?: return null
        val w = px.w
        val h = px.h
        val field = Field(px, radius(lineHeight))
        fun local(r: RectF) = RectF(r).apply { offset(-px.rect.left.toFloat(), -px.rect.top.toFloat()) }
        val inner = local(rect)
        val bound = local(limit)
        val seen = BooleanArray(w * h)
        val extent = RectF(inner)
        val biggest = (lineHeight * 1.2f).toInt()
        fun ink(i: Int) = if (field.raw[i] < 0.35) {
            1
        } else if (field.raw[i] > 0.85) {
            2
        } else {
            0
        }
        val y0 = max(0, inner.top.toInt())
        val y1 = min(h - 1, inner.bottom.toInt())
        val x0 = max(0, inner.left.toInt())
        val x1 = min(w - 1, inner.right.toInt())
        if (y0 < y1 && x0 < x1) {
            val stack = IntArray(w * h)
            for (y in y0..y1) {
                for (x in x0..x1) {
                    if (!(y < y0 + 2 || y > y1 - 2 || x < x0 + 2 || x > x1 - 2)) continue
                    val start = y * w + x
                    val kind = ink(start)
                    if (kind == 0 || seen[start]) continue
                    var top = 0
                    stack[top++] = start
                    seen[start] = true
                    var minX = x
                    var maxX = x
                    var minY = y
                    var maxY = y
                    var big = false
                    while (top > 0 && !big) {
                        val i = stack[--top]
                        val cx = i % w
                        val cy = i / w
                        minX = min(minX, cx)
                        maxX = max(maxX, cx)
                        minY = min(minY, cy)
                        maxY = max(maxY, cy)
                        if (maxX - minX > biggest || maxY - minY > biggest) big = true
                        for (k in 0 until 4) {
                            val nx = cx + intArrayOf(-1, 1, 0, 0)[k]
                            val ny = cy + intArrayOf(0, 0, -1, 1)[k]
                            if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue
                            val j = ny * w + nx
                            if (!seen[j] && ink(j) == kind) {
                                seen[j] = true
                                stack[top++] = j
                            }
                        }
                    }
                    if (!big) extent.union(minX.toFloat(), minY.toFloat(), (maxX + 1).toFloat(), (maxY + 1).toFloat())
                }
            }
        }
        if (!extent.intersect(bound)) return null
        val patch = RectF(extent).apply { offset(px.rect.left.toFloat(), px.rect.top.toFloat()) }
        val ring = local(grown(patch, lineHeight * 0.3f))
        val inPatch = local(patch)
        val skip = mask(obstacles, lineHeight * 0.2f, px.rect, w, h)
        val samples = ArrayList<Rgb>()
        for (y in max(0, ring.top.toInt()) until min(h, ring.bottom.toInt())) {
            for (x in max(0, ring.left.toInt()) until min(w, ring.right.toInt())) {
                if (!inPatch.contains(x + 0.5f, y + 0.5f) && !skip[y * w + x]) samples += field.color(x, y)
            }
        }
        if (samples.isEmpty()) return null
        samples.sortBy { it.luma }
        val m = samples[samples.size / 2]
        val color = Color.rgb((m.r * 255).roundToInt(), (m.g * 255).roundToInt(), (m.b * 255).roundToInt())
        return patch to color
    }

    /**
     * The straight-edged tone box around text on screentone, in page pixels: each side moves out a pixel at a time
     * (left and right first) while at least half of the new row or column stays within 0.12 of the tone, which is
     * followed slowly (20% per step). A side with no edge within 8 line heights stops half a line past the text; fewer
     * than 4 real edges is no box.
     */
    fun captionBox(page: Bitmap, text: RectF, lineHeight: Float, obstacles: List<RectF>): RectF? {
        if (lineHeight < 4 || !textured(page, text, lineHeight, obstacles)) return null
        val reach = max(lineHeight * 10, 200f)
        val px = MangaInk.load(page, grown(text, reach)) ?: return null
        val field = Field(px, radius(lineHeight))
        val w = px.w
        val h = px.h
        val skip = mask(obstacles + text, lineHeight * 0.4f, px.rect, w, h)
        val sx = text.left - lineHeight * 0.3f - px.rect.left
        val sy = text.top - lineHeight * 0.3f - px.rect.top
        val ex = text.right + lineHeight * 0.3f - px.rect.left
        val ey = text.bottom + lineHeight * 0.3f - px.rect.top
        // Inclusive bounds so far: top, bottom, left, right.
        val side = intArrayOf(max(0, sy.toInt()), min(h - 1, ey.toInt()), max(0, sx.toInt()), min(w - 1, ex.toInt()))
        val initial = side.copyOf()
        val limit = (lineHeight * 8).toInt()

        fun values(k: Int, at: Int): Pair<Int, List<Double>> {
            val out = ArrayList<Double>()
            if (k < 2) {
                // Only the outer fifth on each side, beside the text: letters the OCR missed in the middle do not end it.
                val band = max(4, (side[3] - side[2] + 1) / 5)
                var all = 0
                for (x in side[2]..side[3]) {
                    if (x < side[2] + band || x > side[3] - band) {
                        all++
                        if (!skip[at * w + x]) out += field.blur[at * w + x]
                    }
                }
                return all to out
            }
            for (y in side[0]..side[1]) if (!skip[y * w + at]) out += field.blur[y * w + at]
            return (side[1] - side[0] + 1) to out
        }

        val ring = ArrayList<Double>()
        val ax0 = max(0, (sx - lineHeight * 0.5f).toInt())
        val ay0 = max(0, (sy - lineHeight * 0.5f).toInt())
        val ax1 = min(w, (ex + lineHeight * 0.5f).toInt())
        val ay1 = min(h, (ey + lineHeight * 0.5f).toInt())
        for (y in ay0 until ay1) for (x in ax0 until ax1) if (!skip[y * w + x]) ring += field.blur[y * w + x]
        if (ring.size < 20) return null
        val ref = DoubleArray(4) { median(ring) }
        val done = BooleanArray(4)
        val edge = BooleanArray(4)
        val travelled = IntArray(4)
        for (k in intArrayOf(2, 3, 0, 1)) {
            val step = if (k == 0 || k == 2) -1 else 1
            val extent = if (k < 2) h else w
            fun passes(tone: List<Double>) = tone.count { abs(it - ref[k]) <= 0.12 } >= 0.5 * tone.size
            while (!done[k]) {
                val next = side[k] + step
                if (next < 0 || next >= extent) {
                    done[k] = true
                    continue
                }
                val (all, tone) = values(k, next)
                if (tone.size < 0.3 * all) {
                    side[k] = next
                    continue
                }
                // Letters (and their outline) poking out of the OCR boxes fail a few rows: go on when tone returns.
                if (!passes(tone)) {
                    val back = (1..max(1, (lineHeight * 0.6f).toInt())).firstOrNull { d ->
                        val c = next + step * d
                        if (c < 0 || c >= extent) {
                            false
                        } else {
                            val (a, t) = values(k, c)
                            t.size >= 0.3 * a && passes(t)
                        }
                    }
                    if (back != null) {
                        side[k] = next + step * back
                        continue
                    }
                }
                if (passes(tone)) {
                    side[k] = next
                    ref[k] = 0.8 * ref[k] + 0.2 * median(tone)
                    travelled[k]++
                    if (travelled[k] > limit) done[k] = true
                } else {
                    done[k] = true
                    edge[k] = true
                }
            }
            if (!edge[k]) {
                val half = (lineHeight * 0.5f).toInt()
                side[k] = (initial[k] + step * half).coerceIn(0, extent - 1)
            }
        }
        // Only a box with all four edges found counts: one guessed on fewer sides let old letters show.
        if (edge.any { !it }) return null
        val box = RectF(
            (px.rect.left + side[2]).toFloat(),
            (px.rect.top + side[0]).toFloat(),
            (px.rect.left + side[3] + 1).toFloat(),
            (px.rect.top + side[1] + 1).toFloat(),
        )
        return if (box.intersect(0f, 0f, page.width.toFloat(), page.height.toFloat())) box else null
    }

    /**
     * Covers text on screentone: the tone colour of each row (median of the blurred tone around the text in that
     * row, smoothed over half a line height up and down) is laid flat, with a soft edge, over the whole caption box
     * (text the OCR missed in it too), or with no box over the letters' own pixels grown by [grow]. Null when the
     * background is not screentone and there is no box.
     */
    fun cover(
        page: Bitmap,
        lines: List<RectF>,
        caption: RectF?,
        lineHeight: Float,
        grow: Int,
        obstacles: List<RectF>,
    ): Cover? {
        val text = RectF(lines[0]).apply { lines.forEach { union(it) } }
        if (caption == null && !textured(page, text, lineHeight, obstacles)) return null
        val area0 = RectF(caption ?: text).apply { union(text) }
        val px = MangaInk.load(page, grown(area0, lineHeight)) ?: return null
        val w = px.w
        val h = px.h
        val field = Field(px, radius(lineHeight))
        val halo = mask(lines, lineHeight * 0.2f, px.rect, w, h)
        val others = mask(obstacles, lineHeight * 0.2f, px.rect, w, h)
        val inBox = caption?.let { mask(listOf(RectF(it).apply { inset(2f, 2f) }), 0f, px.rect, w, h) }
        val rows = arrayOfNulls<Rgb>(h)
        for (y in 0 until h) {
            val samples = ArrayList<Rgb>()
            for (x in 0 until w) {
                val i = y * w + x
                if (halo[i] || others[i] || (inBox != null && !inBox[i])) continue
                samples += field.color(x, y)
            }
            if (samples.size >= 4) {
                samples.sortBy { it.luma }
                rows[y] = samples[samples.size / 2]
            }
        }
        val any = rows.indexOfFirst { it != null }
        if (any < 0) return null
        var last = rows[any]!!
        val filled = Array(h) { y -> rows[y]?.also { last = it } ?: last }
        val span = max(2 * field.r, (lineHeight / 2).toInt())
        val tone = Array(h) { y ->
            val lo = max(0, y - span)
            val hi = min(h - 1, y + span)
            var r = 0.0
            var g = 0.0
            var b = 0.0
            for (k in lo..hi) {
                r += filled[k].r
                g += filled[k].g
                b += filled[k].b
            }
            val n = (hi - lo + 1).toDouble()
            Rgb(r / n, g / n, b / n)
        }
        val core = mask(lines, 2f, px.rect, w, h)
        val dark = BooleanArray(w * h)
        val light = BooleanArray(w * h)
        for (i in 0 until w * h) {
            if (!halo[i]) continue
            val t = tone[i / w].luma
            if (core[i] && field.raw[i] < t - 0.3) dark[i] = true
            if (field.raw[i] > t + 0.2) light[i] = true
        }
        val od = open(dark, w, h)
        val ol = open(light, w, h)
        val glyphs = BooleanArray(w * h) { od[it] || ol[it] }
        val m = tone[h / 2]
        val background = Color.rgb((m.r * 255).roundToInt(), (m.g * 255).roundToInt(), (m.b * 255).roundToInt())
        val look = MangaInk.look(px, glyphs, background)
        val area = inBox ?: dilate(glyphs, w, h, grow)
        // A soft edge: full inside, two thirds and one third in the two pixel rings outside.
        val alpha = DoubleArray(w * h) { if (area[it]) 1.0 else 0.0 }
        var reached = area
        for (step in 1..2) {
            val next = dilate(reached, w, h, 1)
            for (i in 0 until w * h) if (next[i] && !reached[i]) alpha[i] = 1 - step / 3.0
            reached = next
        }
        val out = IntArray(w * h)
        for (i in 0 until w * h) {
            if (alpha[i] <= 0) continue
            val t = tone[i / w]
            out[i] = Color.argb(
                (alpha[i] * 255).roundToInt(),
                (t.r * 255).roundToInt().coerceIn(0, 255),
                (t.g * 255).roundToInt().coerceIn(0, 255),
                (t.b * 255).roundToInt().coerceIn(0, 255),
            )
        }
        return Cover(Bitmap.createBitmap(out, w, h, Bitmap.Config.ARGB_8888), px.rect, look, background)
    }

    private fun dilate(m: BooleanArray, w: Int, h: Int, n: Int): BooleanArray {
        if (n <= 0) return m
        val out = m.copyOf()
        for (y in 0 until h) {
            for (x in 0 until w) {
                if (!m[y * w + x]) continue
                for (yy in max(0, y - n)..min(h - 1, y + n)) {
                    for (xx in max(0, x - n)..min(w - 1, x + n)) {
                        out[
                            yy * w +
                                xx,
                        ] =
                            true
                    }
                }
            }
        }
        return out
    }

    /** 3 x 3 opening (erode, then dilate): removes dots and specks narrower than 3 px. */
    private fun open(m: BooleanArray, w: Int, h: Int): BooleanArray {
        val eroded = BooleanArray(w * h)
        for (y in 1 until h - 1) {
            for (x in 1 until w - 1) {
                if (!m[y * w + x]) continue
                var all = true
                loop@ for (dy in -1..1) {
                    for (dx in -1..1) {
                        if (!m[(y + dy) * w + x + dx]) {
                            all = false
                            break@loop
                        }
                    }
                }
                eroded[y * w + x] = all
            }
        }
        return dilate(eroded, w, h, 1)
    }
}
