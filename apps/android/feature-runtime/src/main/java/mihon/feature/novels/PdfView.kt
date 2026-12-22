package mihon.feature.novels

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * How a PDF is shown, as plain functions (desktop's `pdf.ts`): fit and zoom, spreads, margin cropping, the page looks
 * and the status line. The rules are the desktop ones; only the units differ (pixels of the screen).
 */
enum class PdfFit(val id: String) {
    PAGE("page"),
    WIDTH("width"),
    ;

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: PAGE
    }
}

enum class PdfSpread(val id: String) {
    AUTO("auto"),
    OFF("off"),
    ON("on"),
    ;

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: AUTO
    }
}

enum class PdfLayoutMode(val id: String) {
    PAGED("paged"),
    SCROLL("scroll"),
    ;

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: PAGED
    }
}

enum class PdfTheme(val id: String) {
    PAPER("paper"),
    SEPIA("sepia"),
    NIGHT("night"),
    BLACK("black"),
    ;

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: PAPER
    }
}

/** What is remembered for one book: how it fits and the zoom on top of that fit (1 = as fitted). */
data class PdfBookPrefs(val fit: PdfFit = PdfFit.PAGE, val zoom: Float = 1f)

/** How every PDF is shown. */
data class PdfViewPrefs(
    val layout: PdfLayoutMode = PdfLayoutMode.PAGED,
    val spread: PdfSpread = PdfSpread.AUTO,
    val coverAlone: Boolean = true,
    val theme: PdfTheme = PdfTheme.PAPER,
    val brightness: Float = 1f,
    val crop: Boolean = false,
)

/** A part of a page as fractions of its width and height. */
data class PdfRect(val x0: Float, val y0: Float, val x1: Float, val y1: Float) {
    companion object {
        val FULL = PdfRect(0f, 0f, 1f, 1f)
    }
}

object PdfView {
    const val MIN_ZOOM = 1f
    const val MAX_ZOOM = 5f
    const val MIN_BRIGHTNESS = 0.5f
    const val MAX_BRIGHTNESS = 1.2f
    const val MIN_SEARCH = 2

    private val json = Json

    fun clampZoom(zoom: Float): Float = if (zoom.isFinite()) zoom.coerceIn(MIN_ZOOM, MAX_ZOOM) else 1f

    fun clampBrightness(value: Float): Float =
        if (value.isFinite()) value.coerceIn(MIN_BRIGHTNESS, MAX_BRIGHTNESS) else 1f

    /** Screen pixels per PDF point for a page of [pageW] x [pageH] points in a [boxW] x [boxH] box. */
    fun fitScale(fit: PdfFit, pageW: Float, pageH: Float, boxW: Float, boxH: Float): Float {
        if (pageW <= 0f || pageH <= 0f) return 1f
        val w = max(1f, boxW) / pageW
        return if (fit == PdfFit.WIDTH) w else min(w, max(1f, boxH) / pageH)
    }

    // -- Stored settings --------------------------------------------------------------------------------------

    fun parseBook(text: String?): PdfBookPrefs {
        val o = obj(text) ?: return PdfBookPrefs()
        return PdfBookPrefs(
            fit = PdfFit.of(o.str("fit")),
            zoom = o.num("zoom")?.let { clampZoom(it.toFloat()) } ?: 1f,
        )
    }

    fun encodeBook(p: PdfBookPrefs): String = buildJsonObject {
        put("fit", p.fit.id)
        put("zoom", clampZoom(p.zoom).toDouble())
    }.toString()

    fun parseView(text: String?): PdfViewPrefs {
        val o = obj(text) ?: return PdfViewPrefs()
        val d = PdfViewPrefs()
        return PdfViewPrefs(
            layout = PdfLayoutMode.of(o.str("layout")),
            spread = PdfSpread.of(o.str("spread")),
            coverAlone = o.bool("coverAlone") ?: d.coverAlone,
            theme = PdfTheme.of(o.str("theme")),
            brightness = o.num("brightness")?.let { clampBrightness(it.toFloat()) } ?: d.brightness,
            crop = o.bool("crop") ?: d.crop,
        )
    }

    fun encodeView(p: PdfViewPrefs): String = buildJsonObject {
        put("layout", p.layout.id)
        put("spread", p.spread.id)
        put("coverAlone", p.coverAlone)
        put("theme", p.theme.id)
        put("brightness", clampBrightness(p.brightness).toDouble())
        put("crop", p.crop)
    }.toString()

    private fun obj(text: String?): JsonObject? =
        runCatching { json.parseToJsonElement(text?.takeIf { it.isNotBlank() } ?: return null) as? JsonObject }
            .getOrNull()

    private fun JsonObject.str(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
    private fun JsonObject.num(key: String) =
        (this[key] as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it.isFinite() }
    private fun JsonObject.bool(key: String) = (this[key] as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull

    // -- Spreads ----------------------------------------------------------------------------------------------

    /** Two pages side by side: always, never, or when the window is clearly wider than tall (sizes in dp). */
    fun useSpread(mode: PdfSpread, widthDp: Float, heightDp: Float, total: Int): Boolean = when {
        total < 2 || mode == PdfSpread.OFF -> false
        mode == PdfSpread.ON -> true
        else -> widthDp >= 600f && widthDp >= heightDp * 1.3f
    }

    /** The page indexes shown together with [page]: one, or a pair (page 1 alone when [cover]). */
    fun spreadPages(page: Int, total: Int, spread: Boolean, cover: Boolean): List<Int> {
        val p = NovelPdf.clampPage(page, total)
        if (!spread || total < 2) return listOf(p)
        if (cover && p == 0) return listOf(0)
        val first = if (cover) p - ((p - 1) % 2) else p - (p % 2)
        return if (first + 1 < total) listOf(first, first + 1) else listOf(first)
    }

    /** The first page of every spread, in order. */
    fun spreadStarts(total: Int, spread: Boolean, cover: Boolean): List<Int> {
        val out = ArrayList<Int>()
        var p = 0
        while (p < total) {
            out += p
            p = spreadPages(p, total, spread, cover).last() + 1
        }
        return out
    }

    /** The first page of the spread before or after the one holding [page]; unchanged at either end. */
    fun spreadStep(page: Int, total: Int, spread: Boolean, cover: Boolean, forward: Boolean): Int {
        val cur = spreadPages(page, total, spread, cover)
        if (forward) return NovelPdf.clampPage(cur.last() + 1, total)
        val before = NovelPdf.clampPage(cur.first() - 1, total)
        return spreadPages(before, total, spread, cover).first()
    }

    // -- Margins ----------------------------------------------------------------------------------------------

    /**
     * The area of a rendered page ([pixels] as ARGB on white) that holds ink; the rest is blank margin. A row or column
     * counts when at least two pixels are clearly darker than paper, so a stray speck does not hold the margin. Blank
     * pages and pages that would lose almost nothing give the whole page. Padded by 1.5% so glyphs never touch.
     */
    fun cropRect(pixels: IntArray, w: Int, h: Int): PdfRect {
        if (w < 8 || h < 8 || pixels.size < w * h) return PdfRect.FULL
        val rows = IntArray(h)
        val cols = IntArray(w)
        for (y in 0 until h) {
            for (x in 0 until w) {
                val c = pixels[y * w + x]
                val a = c ushr 24
                val lo = min((c shr 16) and 0xFF, min((c shr 8) and 0xFF, c and 0xFF))
                if (a > 16 && lo < 215) {
                    rows[y]++
                    cols[x]++
                }
            }
        }
        val x0 = cols.indexOfFirst { it >= 2 }
        val x1 = cols.indexOfLast { it >= 2 }
        val y0 = rows.indexOfFirst { it >= 2 }
        val y1 = rows.indexOfLast { it >= 2 }
        if (x0 < 0 || y0 < 0 || x1 <= x0 || y1 <= y0) return PdfRect.FULL
        val pad = 0.015f
        val r = PdfRect(
            max(0f, x0.toFloat() / w - pad),
            max(0f, y0.toFloat() / h - pad),
            min(1f, (x1 + 1f) / w + pad),
            min(1f, (y1 + 1f) / h + pad),
        )
        val kept = (r.x1 - r.x0) * (r.y1 - r.y0)
        // A page that is nearly all ink, or one with a lone mark in a corner, is shown whole.
        if (kept > 0.96f || r.x1 - r.x0 < 0.2f || r.y1 - r.y0 < 0.2f) return PdfRect.FULL
        return r
    }

    /** A spread's pages share their top and bottom, so the two sheets stay level; each keeps its own sides. */
    fun levelRects(rects: List<PdfRect>): List<PdfRect> {
        if (rects.size < 2) return rects
        val y0 = rects.minOf { it.y0 }
        val y1 = rects.maxOf { it.y1 }
        return rects.map { it.copy(y0 = y0, y1 = y1) }
    }

    // -- Looks ------------------------------------------------------------------------------------------------

    /**
     * The 4x5 colour matrix (offsets on 0..255, as `android.graphics.ColorMatrix`) of a look, or null for none. It is
     * desktop's CSS filter chain: Night and Black invert and turn the hue back so photos stay plausible.
     */
    fun lookMatrix(theme: PdfTheme, brightness: Float): FloatArray? {
        var m = identity()
        when (theme) {
            PdfTheme.PAPER -> Unit
            PdfTheme.SEPIA -> m = mul(saturate(1.1), mul(sepia(0.38), m))
            PdfTheme.NIGHT -> m = mul(hueRotate(180.0), mul(invert(0.9), m))
            PdfTheme.BLACK -> m = mul(hueRotate(180.0), mul(invert(1.0), m))
        }
        val b = clampBrightness(brightness).toDouble()
        val dim = kotlin.math.abs(b - 1) > 0.005
        if (dim) m = mul(scale(b), m)
        if (theme == PdfTheme.PAPER && !dim) return null
        return FloatArray(20) { m[it / 5][it % 5].toFloat() }
    }

    private fun identity() = Array(5) { r -> DoubleArray(5) { c -> if (r == c) 1.0 else 0.0 } }

    /** [a] applied after [b]. */
    private fun mul(a: Array<DoubleArray>, b: Array<DoubleArray>) =
        Array(5) { r -> DoubleArray(5) { c -> (0 until 5).sumOf { k -> a[r][k] * b[k][c] } } }

    private fun rgb(vararg v: Double) = identity().also {
        for (i in 0 until 3) for (j in 0 until 3) it[i][j] = v[i * 3 + j]
    }

    private fun invert(a: Double) = identity().also {
        for (i in 0 until 3) {
            it[i][i] = 1 - 2 * a
            it[i][4] = 255 * a
        }
    }

    private fun scale(b: Double) = identity().also { for (i in 0 until 3) it[i][i] = b }

    private fun sepia(a: Double): Array<DoubleArray> {
        val k = 1 - a
        return rgb(
            0.393 + 0.607 * k, 0.769 - 0.769 * k, 0.189 - 0.189 * k,
            0.349 - 0.349 * k, 0.686 + 0.314 * k, 0.168 - 0.168 * k,
            0.272 - 0.272 * k, 0.534 - 0.534 * k, 0.131 + 0.869 * k,
        )
    }

    private fun saturate(s: Double) = rgb(
        0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s,
        0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s,
        0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s,
    )

    private fun hueRotate(deg: Double): Array<DoubleArray> {
        val c = cos(Math.toRadians(deg))
        val s = sin(Math.toRadians(deg))
        return rgb(
            0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928,
            0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283,
            0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072,
        )
    }

    // -- Position in the scroll layout and the status line --------------------------------------------------------

    /** The page whose area holds scroll position [y] (the last page whose top is at or above it). */
    fun pageAtOffset(tops: List<Float>, y: Float): Int {
        var lo = 0
        var hi = tops.size - 1
        while (lo < hi) {
            val mid = (lo + hi + 1) ushr 1
            if (tops[mid] <= y) lo = mid else hi = mid - 1
        }
        return max(0, lo)
    }

    /** The first and last page number (1-based) shown and the percent: "p. 12 / 340 · 3%". */
    data class Status(val first: Int, val last: Int, val total: Int, val percent: Int)

    fun status(pages: List<Int>, total: Int): Status? {
        if (total <= 0 || pages.isEmpty()) return null
        val a = pages.first() + 1
        val b = pages.last() + 1
        return Status(a, b, total, (NovelPdf.progress(b - 1, total) * 100).toInt())
    }

    /** The text-item folding of search: case and accents ignored. */
    fun fold(s: String): String =
        java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFKD).replace(Regex("\\p{M}+"), "").lowercase()
}
