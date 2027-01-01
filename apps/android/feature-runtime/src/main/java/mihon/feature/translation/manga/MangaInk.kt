package mihon.feature.translation.manga

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.graphics.RectF
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Reads how a balloon's original lettering looks (its colour, and an outline when it has one) and repairs the picture
 * under it, so the translation can be lettered the way the page was.
 */
object MangaInk {
    class Look(val text: Int, val strokeColor: Int?, val strokeWidth: Float)

    /** A page region as ARGB ints, origin top left. */
    class Pixels(val rect: Rect, val w: Int, val h: Int, val data: IntArray) {
        fun lumaAt(i: Int): Double = luma(data[i])

        /** The pixels of [only] as a bitmap; the rest is transparent, so drawing it changes nothing else. */
        fun toBitmap(only: BooleanArray): Bitmap =
            Bitmap.createBitmap(
                IntArray(data.size) {
                    if (only[it]) data[it] or (0xFF shl 24) else 0
                },
                w,
                h,
                Bitmap.Config.ARGB_8888,
            )
    }

    fun load(page: Bitmap, wanted: RectF): Pixels? {
        val r = Rect(
            floor(wanted.left).toInt().coerceAtLeast(0),
            floor(wanted.top).toInt().coerceAtLeast(0),
            ceil(wanted.right).toInt().coerceAtMost(page.width),
            ceil(wanted.bottom).toInt().coerceAtMost(page.height),
        )
        if (r.width() < 2 || r.height() < 2) return null
        val data = IntArray(r.width() * r.height())
        page.getPixels(data, 0, r.width(), r.left, r.top, r.width(), r.height())
        return Pixels(r, r.width(), r.height(), data)
    }

    fun luma(c: Int): Double = (0.299 * Color.red(c) + 0.587 * Color.green(c) + 0.114 * Color.blue(c)) / 255.0

    fun distance(a: Int, b: Int) =
        abs(Color.red(a) - Color.red(b)) + abs(Color.green(a) - Color.green(b)) + abs(Color.blue(a) - Color.blue(b))

    /**
     * The pixels of the original letters inside [lines] (page pixels): those clearly away from the colour around
     * them, sampled per line so a gradient behind the text is not mistaken for ink.
     */
    fun inkMask(px: Pixels, lines: List<RectF>, padX: Float = 0f, background: (RectF) -> Int): BooleanArray {
        val mask = BooleanArray(px.w * px.h)
        for (line in lines) {
            val bg = background(line)
            val l = floor(line.left - px.rect.left - 2 - padX).toInt().coerceAtLeast(0)
            val t = floor(line.top - px.rect.top - 2).toInt().coerceAtLeast(0)
            val r = ceil(line.right - px.rect.left + 2 + padX).toInt().coerceAtMost(px.w)
            val b = ceil(line.bottom - px.rect.top + 2).toInt().coerceAtMost(px.h)
            for (y in t until b) {
                for (x in l until r) {
                    if (distance(px.data[y * px.w + x], bg) > 110) mask[y * px.w + x] = true
                }
            }
        }
        return mask
    }

    /**
     * The letters' colour, and their outline when there is one: ink both clearly darker and clearly lighter than the
     * background, where the part that touches the background is the outline.
     */
    fun look(px: Pixels, mask: BooleanArray, background: Int): Look? {
        val bgLuma = luma(background)
        val dark = ArrayList<Int>()
        val light = ArrayList<Int>()
        for (i in mask.indices) {
            if (!mask[i]) continue
            val l = px.lumaAt(i)
            if (l < bgLuma - 0.25) {
                dark += i
            } else if (l > bgLuma + 0.25) {
                light += i
            }
        }
        val total = dark.size + light.size
        if (total < 12) return null
        fun median(idx: List<Int>) = px.data[idx.sortedBy { px.lumaAt(it) }[idx.size / 2]] or (0xFF shl 24)
        val both = dark.size > total * 0.15 && light.size > total * 0.15
        if (!both) return Look(median(if (dark.size >= light.size) dark else light), null, 0f)
        fun edgeShare(idx: List<Int>): Double {
            var edge = 0
            for (i in idx) {
                val x = i % px.w
                val y = i / px.w
                if ((x > 0 && !mask[i - 1]) || (x < px.w - 1 && !mask[i + 1]) ||
                    (y > 0 && !mask[i - px.w]) || (y < px.h - 1 && !mask[i + px.w])
                ) {
                    edge++
                }
            }
            return edge.toDouble() / max(1, idx.size)
        }
        val darkEdge = edgeShare(dark)
        val lightEdge = edgeShare(light)
        val (outline, fill) = if (darkEdge >= lightEdge) dark to light else light to dark
        // Outline area is about its perimeter times its width; the perimeter is the fill's own edge length.
        val inFill = BooleanArray(mask.size).also { f -> fill.forEach { f[it] = true } }
        var perimeter = 0
        for (i in fill) {
            val x = i % px.w
            val y = i / px.w
            if (x == 0 || !inFill[i - 1] || x == px.w - 1 || !inFill[i + 1] ||
                y == 0 || !inFill[i - px.w] || y == px.h - 1 || !inFill[i + px.w]
            ) {
                perimeter++
            }
        }
        val width = (outline.size.toDouble() / max(1, perimeter)).coerceIn(1.0, 6.0).toFloat()
        return Look(median(fill), median(outline), width)
    }

    /**
     * Paints over the original letters with the picture around them: each covered pixel takes the colours found left,
     * right, above and below it, weighted by distance, so gradients and soft shading carry on underneath.
     */
    fun repair(px: Pixels, mask: BooleanArray, grow: Int, avoid: BooleanArray? = null): BooleanArray {
        val w = px.w
        val h = px.h
        var cover = mask
        if (grow > 0) {
            val out = cover.copyOf()
            for (y in 0 until h) {
                for (x in 0 until w) {
                    if (!cover[y * w + x]) continue
                    for (yy in max(0, y - grow)..min(h - 1, y + grow)) {
                        for (xx in max(0, x - grow)..min(w - 1, x + grow)) out[yy * w + xx] = true
                    }
                }
            }
            cover = out
        }
        if (avoid != null) cover = BooleanArray(cover.size) { cover[it] && !avoid[it] }
        val source = px.data.copyOf()
        val dirs = arrayOf(intArrayOf(-1, 0), intArrayOf(1, 0), intArrayOf(0, -1), intArrayOf(0, 1))
        for (y in 0 until h) {
            for (x in 0 until w) {
                if (!cover[y * w + x]) continue
                var r = 0.0
                var g = 0.0
                var b = 0.0
                var weight = 0.0
                for (d in dirs) {
                    var xx = x
                    var yy = y
                    var steps = 0
                    while (xx in 0 until w && yy in 0 until h && cover[yy * w + xx]) {
                        xx += d[0]
                        yy += d[1]
                        steps++
                    }
                    if (xx !in 0 until w || yy !in 0 until h) continue
                    if (avoid != null && avoid[yy * w + xx]) continue
                    val c = source[yy * w + xx]
                    val k = 1.0 / (steps * steps)
                    r += Color.red(c) * k
                    g += Color.green(c) * k
                    b += Color.blue(c) * k
                    weight += k
                }
                if (weight > 0) {
                    px.data[y * w + x] = Color.rgb((r / weight).toInt(), (g / weight).toInt(), (b / weight).toInt())
                }
            }
        }
        return cover
    }
}
