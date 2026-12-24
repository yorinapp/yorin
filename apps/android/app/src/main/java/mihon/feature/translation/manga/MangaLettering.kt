package mihon.feature.translation.manga

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import yorin.core.translation.TranslationBalloon
import yorin.core.translation.TranslationBox
import yorin.core.translation.TranslationFitInput
import yorin.core.translation.TranslationManga
import yorin.core.translation.TranslationPage
import yorin.core.translation.TranslationReadingMode
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** How the translated text is drawn: [font] is one of [FONTS]; [textCase] is `auto`, `upper` or `normal`. */
data class MangaStyle(
    val font: String = "",
    val textCase: String = "auto",
    val mode: TranslationReadingMode = TranslationReadingMode.MANGA,
    val locale: Locale = Locale.ENGLISH,
    /** `page` takes the original's colours and outline; `plain` letters in black or white. */
    val colors: String = "page",
    /** A fixed size in points on a phone-wide page; 0 follows the original lettering. */
    val size: Int = 0,
)

/**
 * Covers the original text of each balloon and letters its translation in the box, shrinking the text to fit (the
 * contract's `fitText`, then a real measure with the platform's text engine, which shapes Arabic and orders bidi).
 */
object MangaLettering {
    val FONTS = listOf("", "clean", "narrow", "serif")

    private fun typeface(font: String): Typeface = when (font) {
        "clean" -> Typeface.create("sans-serif", Typeface.BOLD)
        "narrow" -> Typeface.create("sans-serif-condensed", Typeface.BOLD)
        "sans" -> Typeface.create("sans-serif", Typeface.NORMAL)
        "sans-bold" -> Typeface.create("sans-serif", Typeface.BOLD)
        "serif" -> Typeface.create("serif", Typeface.BOLD)
        "serif-bold" -> Typeface.create("serif", Typeface.BOLD)
        "mono" -> Typeface.MONOSPACE
        "condensed" -> Typeface.create("sans-serif-condensed", Typeface.BOLD)
        else -> Typeface.create("sans-serif-medium", Typeface.NORMAL)
    }

    /** Casing: comics letter in capitals (`auto`), `normal` turns shouting into sentences. */
    fun applyCase(text: String, textCase: String, mode: TranslationReadingMode, locale: Locale): String = when {
        textCase == "upper" -> text.uppercase(locale)
        textCase == "auto" && mode == TranslationReadingMode.COMIC -> text.uppercase(locale)
        textCase == "normal" && text == text.uppercase(locale) && text.any { it.isLetter() } ->
            text.lowercase(locale).replaceFirstChar { it.titlecase(locale) }
        else -> text
    }

    /** A blurred copy that still shows the page's layout: the page while its balloons are not translated. */
    fun blurred(source: Bitmap): Bitmap {
        val small = Bitmap.createScaledBitmap(
            source,
            max(1, source.width / 24),
            max(1, source.height / 24),
            true,
        )
        val out = Bitmap.createScaledBitmap(small, source.width, source.height, true)
        small.recycle()
        return out
    }

    /** [sized] is false for a closed region too big to be one balloon (joined lobes): it still marks the outline. */
    private class Interior(
        val rect: RectF,
        val round: Boolean,
        val shape: Path,
        val sized: Boolean,
        val contains: (Float, Float) -> Boolean,
    )

    /**
     * Renders [letters] over [source], which is not changed. A closed flat balloon is filled in its own shape; a
     * gradient box, shading or text on art only has its letters painted out with the picture around them. Sound
     * effects (much bigger text on art) stay as drawn when [skipEffects].
     */
    fun render(
        source: Bitmap,
        letters: List<Pair<TranslationBalloon, String>>,
        style: MangaStyle,
        page: TranslationPage,
        skipEffects: Boolean = true,
        regions: Map<Int, Region> = emptyMap(),
    ): Bitmap {
        val out = source.copy(Bitmap.Config.ARGB_8888, true)
        val canvas = Canvas(out)
        val w = out.width
        val h = out.height
        val all = page.lines.map { min(it.w * w, it.h * h) }.sorted()
        val usual = all.getOrNull(all.size / 2)?.toFloat() ?: 0f
        class Pending(
            val text: String,
            val cover: RectF,
            val color: Int,
            val strokeColor: Int?,
            val strokeWidth: Float,
            val font: String,
            val size: Int?,
            val block: Block? = null,
        )
        val pending = ArrayList<Pending>()
        for ((balloon, translated) in letters) {
            val originals = balloon.lines.mapNotNull { page.lines.getOrNull(it) }
            val glyphs = originals.flatMap { it.text.toList() }.filter { it.isLetter() }
            // "As written" keeps capitals when the original was lettered in capitals.
            val upper = glyphs.size >= 3 && glyphs.count { it.isUpperCase() } > glyphs.size * 0.8
            val textCase = if (style.textCase == "auto" && upper) "upper" else style.textCase
            val text = applyCase(translated, textCase, style.mode, style.locale).trim()
            if (text.isEmpty()) continue
            val textBox = RectF(
                (balloon.x * w).toFloat(),
                (balloon.y * h).toFloat(),
                ((balloon.x + balloon.w) * w).toFloat(),
                ((balloon.y + balloon.h) * h).toFloat(),
            )
            if (textBox.width() < 2 || textBox.height() < 2) continue
            val lineBoxes = originals.map {
                RectF(
                    (it.x * w).toFloat(),
                    (it.y * h).toFloat(),
                    ((it.x + it.w) * w).toFloat(),
                    ((it.y + it.h) * h).toFloat(),
                )
            }
            val inkLines = lineBoxes.ifEmpty { listOf(textBox) }
            val sizes = inkLines.map { min(it.width(), it.height()) }.sorted()
            val thickness = sizes[sizes.size / 2]
            val fill = sampleFill(source, textBox)
            val others = page.lines.filterIndexed { i, _ -> i !in balloon.lines }.map { pageBox(it, w, h) }
            val united = RectF(inkLines[0]).apply { inkLines.forEach { union(it) } }
            // A caption box counts when found on all four sides and holding the text; then no balloon is tried:
            // letters in an outline wall off bits of tone that a flood takes for a closed balloon.
            val captionBox = balloon.lines.mapNotNull { regions[it] }.filter { it.caption }.map { it.rect }
                .takeIf { it.isNotEmpty() }?.let { r -> RectF(r[0]).apply { r.forEach { union(it) } } }
                ?.takeIf { box ->
                    val need = RectF(united).apply { inset(-thickness * 0.3f, -thickness * 0.3f) }
                    need.intersect(0f, 0f, w.toFloat(), h.toFloat())
                    RectF(box).apply { inset(-2f, -2f) }.contains(need)
                }
            val closed = if (captionBox != null) {
                null
            } else {
                balloonInterior(source, textBox, fill)?.takeIf {
                    MangaTone.plainInside(source, textBox, thickness, others + textBox, it.rect, it.contains)
                }
            }
            val inside = closed?.takeIf { it.sized }
            if (inside == null && skipEffects && usual > 0 && thickness > usual * 1.9f) continue

            val grow = max(2, (thickness * 0.12f).roundToInt())
            // OCR boxes can clip the first or last letter: look a little past the line ends.
            val padX = thickness * 0.5f
            val region = RectF(textBox).apply { inkLines.forEach { union(it) } }
                .apply { inset(-(grow + 6f + padX), -(grow + 6f)) }
            val pixels = MangaInk.load(source, region)
            val mask = pixels?.let { MangaInk.inkMask(it, inkLines, padX) { line -> sampleFill(source, line) } }
            // The balloon's outline is not ink and stays as drawn: letters are cleared inside it and past it, and the
            // band of the outline's own width is left alone (repair never takes colour from it).
            var avoid: BooleanArray? = null
            var flatOutside: BooleanArray? = null
            var outsideInk = false
            if (closed != null && pixels != null && mask != null) {
                val band = max(6f, thickness * 0.35f)
                val near = BooleanArray(mask.size)
                val inFlood = BooleanArray(mask.size)
                val offsets = floatArrayOf(-band, 0f, band)
                for (y in 0 until pixels.h) {
                    for (x in 0 until pixels.w) {
                        val px = pixels.rect.left + x + 0.5f
                        val py = pixels.rect.top + y + 0.5f
                        val i = y * pixels.w + x
                        inFlood[i] = closed.contains(px, py)
                        if (inFlood[i]) continue
                        near[i] = offsets.any { dy ->
                            offsets.any { dx -> (dx != 0f || dy != 0f) && closed.contains(px + dx, py + dy) }
                        }
                    }
                }
                avoid = near
                for (i in mask.indices) {
                    if (mask[i] && !inFlood[i] && near[i]) mask[i] = false
                    if (mask[i] && !inFlood[i]) outsideInk = true
                }
                if (inside != null && isFlat(source, inside.rect)) {
                    // The fill covers the inside; only letters past the outline still need repairing.
                    flatOutside = BooleanArray(mask.size) { mask[it] && !inFlood[it] }
                }
            }
            val look = if (style.colors != "plain" && pixels != null && mask != null) {
                MangaInk.look(pixels, mask, fill)
            } else {
                null
            }

            if (inside == null) {
                val tone = captionBox?.let { MangaTone.cover(source, inkLines, it, thickness, grow, others) }
                val lettering = Lettering(text, style, w)
                val room: RectF
                val colors: Colors
                var narration = false
                if (tone != null && captionBox != null) {
                    canvas.drawBitmap(tone.patch, tone.rect.left.toFloat(), tone.rect.top.toFloat(), null)
                    tone.patch.recycle()
                    val r = TranslationManga.letteringRoom(box(united), box(captionBox), thickness.toDouble())
                    room = RectF(r.x.toFloat(), r.y.toFloat(), r.maxX.toFloat(), r.maxY.toFloat())
                    colors = Colors(cover = tone.background)
                    narration = true
                } else {
                    val patch = if (MangaTone.smooth(source, united, thickness, others)) {
                        null
                    } else {
                        MangaTone.patch(source, inkLines, thickness, others)
                    }
                    if (patch != null) {
                        // Tone, hatching or art and no box: one flat rounded patch, lettered inside it.
                        canvas.drawRoundRect(
                            patch.first,
                            thickness * 0.2f,
                            thickness * 0.2f,
                            Paint(Paint.ANTI_ALIAS_FLAG).apply { color = patch.second },
                        )
                        room = RectF(patch.first).apply { inset(thickness * 0.15f, thickness * 0.15f) }
                        colors = Colors(cover = patch.second)
                    } else {
                        // Paper or a soft gradient: repaired from the picture around the letters.
                        if (pixels != null && mask != null) repairInto(canvas, pixels, mask, grow, avoid)
                        room = freeRoom(source, united, thickness) { lettering.fitsAtTarget(it, thickness) }
                        colors = Colors(fill = fill, look = look)
                    }
                }
                room.intersect(0f, 0f, w.toFloat(), h.toFloat())
                pending += Pending(
                    text,
                    room,
                    Color.BLACK,
                    null,
                    0f,
                    style.font,
                    null,
                    Block(thickness, colors, narration),
                )
                continue
            }

            val flat = isFlat(source, inside.rect)
            // Where the lettering goes: around the original text's centre (a joined balloon's middle is its seam),
            // as big as the text cover or 1.3 x 1.4 times the text, within the room the balloon gives.
            val base = letteringBox(textBox, balloon.vertical, w, h)
            fun around(room: RectF): RectF {
                val pad = max(4f, min(base.width(), base.height()) * 0.16f)
                val bw = min(room.width(), max(base.width() + pad * 2, base.width() * 1.3f))
                val bh = min(room.height(), max(base.height() + pad * 2, base.height() * 1.4f))
                val cx = base.centerX().clampTo(room.left + bw / 2, room.right - bw / 2)
                val cy = base.centerY().clampTo(room.top + bh / 2, room.bottom - bh / 2)
                return RectF(cx - bw / 2, cy - bh / 2, cx + bw / 2, cy + bh / 2)
            }
            val cover: RectF
            if (flat) {
                val paint = Paint().apply { color = fill }
                canvas.drawPath(inside.shape, paint)
                val outside = flatOutside
                if (pixels != null && outside != null && outsideInk) repairInto(canvas, pixels, outside, grow, avoid)
                val r = RectF(inside.rect).apply { inset(1f, 1f) }
                val k = if (inside.round) 0.15f else 0.04f
                cover =
                    fitInside(around(RectF(r).apply { inset(r.width() * k, r.height() * k) }), inside, textBox.width())
            } else {
                if (pixels != null && mask != null) repairInto(canvas, pixels, mask, grow, avoid)
                cover = fitInside(
                    around(RectF(inside.rect).apply { inset(width() * 0.06f, height() * 0.1f) }),
                    inside,
                    textBox.width(),
                )
            }

            var color = if (MangaInk.luma(fill) > 0.45) Color.BLACK else Color.WHITE
            var strokeColor: Int? = null
            var strokeWidth = 0f
            if (look != null) {
                if (look.strokeColor != null) {
                    color = look.text
                    strokeColor = look.strokeColor
                    strokeWidth = look.strokeWidth / max(1f, thickness)
                } else if (abs(MangaInk.luma(look.text) - MangaInk.luma(fill)) > 0.35) {
                    color = look.text
                }
            }
            // Rectangular boxes are narration: they get a book face unless the reader picked a font.
            val font = if (!inside.round && style.font.isEmpty()) "serif-bold" else style.font
            val originalSize = (thickness * 1.1f).roundToInt().takeIf { lineBoxes.isNotEmpty() }
            pending += Pending(text, cover, color, strokeColor, strokeWidth, font, originalSize)
        }
        // Lettering comes last: joined balloons share one inside, and clearing the second must not wipe the first.
        for (p in pending) {
            if (p.block != null) {
                letterBlock(canvas, p.text, p.cover, p.block, style, w)
                continue
            }
            letter(canvas, p.text, p.cover, p.color, p.strokeColor, p.strokeWidth, p.font, w, p.size, style.size)
        }
        return out
    }

    /** A line's enclosing region in page pixels: a screentone caption box, or a closed balloon. */
    class Region(val rect: RectF, val caption: Boolean)

    /** A block with no closed balloon (caption on tone, or free text), lettered by [letterBlock]. */
    private class Block(val lineHeight: Float, val colors: Colors, val narration: Boolean)

    /**
     * How a block's colours are chosen: on a [cover] laid over the original, dark letters with a light outline when
     * the cover is light (luma 0.35 or more), else the reverse; on the page itself (free text), the original
     * letters' [look] when found, against the paper [fill].
     */
    private class Colors(val cover: Int? = null, val fill: Int = Color.WHITE, val look: MangaInk.Look? = null)

    /** The text and face of a block, for trying rooms before lettering. */
    private class Lettering(val text: String, val style: MangaStyle, val pageW: Int, face: String = style.font) {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = typeface(face) }
        val fixed: Double? = if (style.size > 0) style.size * pageW / 390.0 else null

        fun fit(room: RectF, lineHeight: Float, extra: Float = 0f) = TranslationManga.fitBlock(
            text,
            room.width().toDouble(),
            room.height().toDouble(),
            lineHeight.toDouble(),
            fixed,
        ) { line, points ->
            paint.textSize = points.toFloat()
            paint.measureText(line).toDouble() + extra * 2
        }

        /** The block fits [room] at its starting size (the original line height or the fixed size). */
        fun fitsAtTarget(room: RectF, lineHeight: Float): Boolean {
            val fit = fit(room, lineHeight)
            return !fit.overflow && fit.size >= (fixed ?: lineHeight.toDouble()) - 1e-6
        }
    }

    private fun box(r: RectF) = TranslationBox(
        r.left.toDouble(),
        r.top.toDouble(),
        r.width().toDouble(),
        r.height().toDouble(),
    )

    /**
     * Room for free text on smooth paper: from the text's box grown 15%, widen (4% of its width per side and step, up
     * to twice the width), then heighten (0.25 line heights per side and step, up to 2 more) while the added strips
     * hold no ink (every pixel within 0.2 luma of the paper) and the text does not yet fit at its original size.
     */
    private fun freeRoom(page: Bitmap, text: RectF, lineHeight: Float, fits: (RectF) -> Boolean): RectF {
        val bounds = RectF(0f, 0f, page.width.toFloat(), page.height.toFloat())
        val room = RectF(text).apply {
            inset(-text.width() * 0.075f, -text.height() * 0.075f)
            intersect(bounds)
        }
        if (fits(room)) return room
        val want = RectF(text).apply {
            inset(-text.width() * 0.6f, -lineHeight * 1.2f)
            intersect(bounds)
        }
        val px = MangaInk.load(page, want) ?: return room
        val paper = MangaInk.luma(sampleFill(page, text))
        fun clear(r: RectF): Boolean {
            val x0 = floor(r.left - px.rect.left).toInt()
            val x1 = ceil(r.right - px.rect.left).toInt()
            val y0 = floor(r.top - px.rect.top).toInt()
            val y1 = ceil(r.bottom - px.rect.top).toInt()
            if (x0 < 0 || y0 < 0 || x1 > px.w || y1 > px.h) return false
            for (y in y0 until y1) for (x in x0 until x1) if (abs(px.lumaAt(y * px.w + x) - paper) > 0.2) return false
            return true
        }
        while (room.width() < text.width() * 2 && !fits(room)) {
            val d = text.width() * 0.04f
            if (!clear(RectF(room.left - d, room.top, room.left, room.bottom)) ||
                !clear(RectF(room.right, room.top, room.right + d, room.bottom))
            ) {
                break
            }
            room.inset(-d, 0f)
        }
        while (room.height() < text.height() + lineHeight * 2 && !fits(room)) {
            val d = lineHeight * 0.25f
            if (!clear(RectF(room.left, room.top - d, room.right, room.top)) ||
                !clear(RectF(room.left, room.bottom, room.right, room.bottom + d))
            ) {
                break
            }
            room.inset(0f, -d)
        }
        return room
    }

    private fun pageBox(l: yorin.core.translation.TranslationOcrLine, w: Int, h: Int) =
        RectF((l.x * w).toFloat(), (l.y * h).toFloat(), ((l.x + l.w) * w).toFloat(), ((l.y + l.h) * h).toFloat())

    /** Each line's region (items 13, 18): its screentone caption box when it sits on tone, else its closed balloon. */
    fun lineRegions(page: TranslationPage, source: Bitmap, minConfidence: Double): Map<Int, Region> {
        val w = source.width
        val h = source.height
        val boxes = page.lines.map { pageBox(it, w, h) }
        val out = HashMap<Int, Region>()
        for ((i, l) in page.lines.withIndex()) {
            if (l.confidence < minConfidence || l.text.isBlank()) continue
            val box = boxes[i]
            if (box.width() < 2 || box.height() < 2) continue
            val caption = MangaTone.captionBox(source, box, min(box.width(), box.height()), boxes)
            if (caption != null) {
                out[i] = Region(caption, true)
            } else {
                val line = min(box.width(), box.height())
                balloonInterior(source, box, sampleFill(source, box))
                    ?.takeIf { it.sized && MangaTone.plainInside(source, box, line, boxes, it.rect, it.contains) }
                    ?.let { out[i] = Region(it.rect, false) }
            }
        }
        return out
    }

    /**
     * One block per balloon or caption: split per balloon (items 13, 13b), then joined per caption (item 18), with
     * each line's [regions] computed once.
     */
    fun blocks(
        balloons: List<TranslationBalloon>,
        page: TranslationPage,
        source: Bitmap,
        mode: TranslationReadingMode,
        minConfidence: Double,
        regions: Map<Int, Region>,
    ): List<TranslationBalloon> {
        // Splitting and joining go by closed balloons only: caption boxes are found too rarely on real scans to keep
        // lines apart (or together).
        val enclosing = regions.filterValues { !it.caption }
        val split = splitByBalloon(balloons, page, source, mode, minConfidence, enclosing)
        val w = source.width.toDouble()
        val h = source.height.toDouble()
        return TranslationManga.mergeBlocks(
            split,
            TranslationPage(w, h, page.lines),
            enclosing.mapValues { (_, r) ->
                TranslationBox(r.rect.left / w, r.rect.top / h, r.rect.width() / w, r.rect.height() / h)
            },
            mode,
        )
    }

    /**
     * Letters a block with no closed balloon in [room] (items 19 to 21): one size for the whole block, starting at the
     * original line height (or the reader's size), shrunk and re-wrapped by real widths down to 0.45 x, clipped to the
     * room. Colours are the original letters' (outline drawn outside them); a free text's fill only decides when the
     * letters would not read on it.
     */
    private fun letterBlock(canvas: Canvas, text: String, room: RectF, block: Block, style: MangaStyle, pageW: Int) {
        if (room.width() <= 4 || room.height() <= 4) return
        var color = Color.BLACK
        var strokeColor: Int? = null
        var strokeWidth = 0f
        val colors = block.colors
        if (colors.cover != null) {
            val light = MangaInk.luma(colors.cover) >= 0.35
            color = if (light) Color.BLACK else Color.WHITE
            strokeColor = if (light) Color.WHITE else Color.BLACK
            strokeWidth = (block.lineHeight * 0.1f).coerceIn(1.5f, 4f)
        } else {
            color = if (MangaInk.luma(colors.fill) > 0.45) Color.BLACK else Color.WHITE
            val look = colors.look
            if (look != null && style.colors != "plain") {
                if (look.strokeColor != null) {
                    color = look.text
                    strokeColor = look.strokeColor
                    strokeWidth = look.strokeWidth.coerceAtLeast(1f).coerceAtMost(max(1f, block.lineHeight * 0.2f))
                } else if (abs(MangaInk.luma(look.text) - MangaInk.luma(colors.fill)) > 0.35) {
                    color = look.text
                }
            }
        }
        val face = if (block.narration && style.font.isEmpty()) "serif-bold" else style.font
        val lettering = Lettering(text, style, pageW, face)
        val paint = lettering.paint.apply { textAlign = Paint.Align.CENTER }
        val fit = lettering.fit(room, block.lineHeight, strokeWidth)
        val size = fit.size.toFloat()
        paint.textSize = size
        val step = size * 1.12f
        val metrics = paint.fontMetrics
        canvas.save()
        canvas.clipRect(room)
        var y = room.centerY() - step * fit.lines.size / 2
        for (line in fit.lines) {
            val baseline = y + (step - (metrics.descent - metrics.ascent)) / 2 - metrics.ascent
            if (strokeColor != null) {
                // The outline alone, twice its width and drawn under the letters, so only its outer half shows.
                val halo = TextPaint(paint).apply {
                    this.style = Paint.Style.STROKE
                    this.strokeWidth = strokeWidth * 2
                    strokeJoin = Paint.Join.ROUND
                    this.color = strokeColor
                }
                canvas.drawText(line, room.centerX(), baseline, halo)
            }
            paint.color = color
            canvas.drawText(line, room.centerX(), baseline, paint)
            y += step
        }
        canvas.restore()
    }

    /**
     * The OCR groups lines by distance, so two balloons that touch become one and the translation lands on the seam.
     * Each line is checked for the closed balloon it sits in; lines in different balloons are grouped again per
     * balloon, with the core's rules, before anything is translated.
     */
    fun splitByBalloon(
        balloons: List<TranslationBalloon>,
        page: TranslationPage,
        source: Bitmap,
        mode: TranslationReadingMode,
        minConfidence: Double,
        regions: Map<Int, Region>,
    ): List<TranslationBalloon> {
        val w = source.width
        val h = source.height
        fun area(r: RectF) = r.width() * r.height()
        val out = ArrayList<TranslationBalloon>()
        for (balloon in balloons) {
            if (balloon.lines.size < 2) {
                out += balloon
                continue
            }
            class Group(val inside: RectF?, val lines: MutableList<Int>)
            val groups = ArrayList<Group>()
            for (i in balloon.lines) {
                val l = page.lines.getOrNull(i) ?: continue
                val box = RectF(
                    (l.x * w).toFloat(),
                    (l.y * h).toFloat(),
                    ((l.x + l.w) * w).toFloat(),
                    ((l.y + l.h) * h).toFloat(),
                )
                if (box.width() < 2 || box.height() < 2) {
                    groups.firstOrNull()?.lines?.add(i) ?: groups.add(Group(null, mutableListOf(i)))
                    continue
                }
                val inside = regions[i]?.rect
                val k = groups.indexOfFirst { g ->
                    val a = g.inside
                    when {
                        a != null && inside != null -> {
                            val x = RectF()
                            x.setIntersect(a, inside) && area(x) > 0.5f * min(area(a), area(inside))
                        }
                        a == null && inside == null -> true
                        a != null -> a.contains(box.centerX(), box.centerY())
                        else -> false
                    }
                }
                if (k >= 0) groups[k].lines += i else groups += Group(inside, mutableListOf(i))
            }
            // Joined balloons (two lobes, one outline) share one inside: their text is centred on different axes.
            // Lines (top to bottom) are cut where both edges jump the same way; left-aligned narration keeps its
            // left edge and is never cut.
            val cut = groups.flatMap { group ->
                val sorted = group.lines.sortedBy { page.lines[it].y }
                val parts = mutableListOf(mutableListOf<Int>())
                for (i in sorted) {
                    val previous = parts.last().lastOrNull()
                    if (previous != null) {
                        val a = page.lines[previous]
                        val b = page.lines[i]
                        val limit = max(a.w, b.w) * 0.15
                        val left = b.x - a.x
                        val right = (b.x + b.w) - (a.x + a.w)
                        val jumpsRight = left > limit && right > limit
                        val jumpsLeft = left < -limit && right < -limit
                        if (jumpsRight || jumpsLeft) parts += mutableListOf<Int>()
                    }
                    parts.last() += i
                }
                parts.map { Group(group.inside, it) }
            }
            if (cut.size < 2) {
                out += balloon
                continue
            }
            for (group in cut) {
                val part = TranslationPage(page.width, page.height, group.lines.map { page.lines[it] })
                for (b in TranslationManga.balloons(part, mode, minConfidence)) {
                    out += b.copy(lines = b.lines.map { group.lines[it] })
                }
            }
        }
        return out.mapIndexed { i, b -> b.copy(id = i + 1) }
    }

    /** Shrinks [box] around its centre until its corners and side midpoints are inside the balloon's real outline. */
    private fun fitInside(box: RectF, inside: Interior, textWidth: Float): RectF {
        val r = RectF(box)
        fun fits() = listOf(
            r.left to r.top,
            r.right to r.top,
            r.left to r.bottom,
            r.right to r.bottom,
            r.centerX() to r.top,
            r.centerX() to r.bottom,
            r.left to r.centerY(),
            r.right to r.centerY(),
        ).all { (x, y) -> inside.contains(x, y) }
        var step = 0
        while (!fits() && step < 14 && r.width() * 0.92f >= textWidth * 0.6f) {
            r.inset(r.width() * 0.02f, r.height() * 0.01f)
            step++
        }
        return r
    }

    /** [page] with the outline marks the OCR read at the ends of lines that touch a balloon's outline dropped. */
    fun dropOutlineMarks(page: TranslationPage, source: Bitmap): TranslationPage {
        val w = source.width
        val h = source.height
        return page.copy(
            lines = page.lines.map { l ->
                val box = RectF(
                    (l.x * w).toFloat(),
                    (l.y * h).toFloat(),
                    ((l.x + l.w) * w).toFloat(),
                    ((l.y + l.h) * h).toFloat(),
                )
                if (box.width() < 2 || box.height() < 2 || l.text.none { it in "/|\\1lI" }) return@map l
                val closed = balloonInterior(source, box, sampleFill(source, box)) ?: return@map l
                val cleaned = OutlineTokens.clean(
                    l.text,
                    touchesStart = !closed.contains(box.left + 2, box.centerY()),
                    touchesEnd = !closed.contains(box.right - 2, box.centerY()),
                )
                if (cleaned.isEmpty()) l else l.copy(text = cleaned)
            },
        )
    }

    /** Repairs [mask] in [pixels] and draws only the repaired pixels, so nothing else on the page is touched. */
    private fun repairInto(
        canvas: Canvas,
        pixels: MangaInk.Pixels,
        mask: BooleanArray,
        grow: Int,
        avoid: BooleanArray?,
    ) {
        val cover = MangaInk.repair(pixels, mask, grow, avoid)
        val patch = pixels.toBitmap(cover)
        canvas.drawBitmap(patch, pixels.rect.left.toFloat(), pixels.rect.top.toFloat(), null)
        patch.recycle()
    }

    /** True when the balloon's colour 12% from its top and bottom is about the same: no gradient or shading. */
    private fun isFlat(page: Bitmap, rect: RectF): Boolean {
        fun probe(y: Float) = sampleFill(page, RectF(rect.centerX() - 6, y, rect.centerX() + 6, y + 4))
        val top = probe(rect.top + rect.height() * 0.12f)
        val bottom = probe(rect.bottom - rect.height() * 0.12f - 4)
        return MangaInk.distance(top, bottom) < 40
    }

    /** The colour just outside [rect]: the median (by brightness) of its ring. */
    fun sampleFill(page: Bitmap, around: RectF): Int {
        val l = (around.left - 5).coerceAtLeast(0f)
        val t = (around.top - 5).coerceAtLeast(0f)
        val r = (around.right + 5).coerceAtMost(page.width.toFloat()) - 1
        val b = (around.bottom + 5).coerceAtMost(page.height.toFloat()) - 1
        if (r - l < 2 || b - t < 2) return Color.WHITE
        val samples = ArrayList<Int>()
        val steps = 24
        for (i in 0..steps) {
            val fx = l + (r - l) * i / steps
            val fy = t + (b - t) * i / steps
            samples += page.getPixel(fx.toInt(), t.toInt())
            samples += page.getPixel(fx.toInt(), b.toInt())
            samples += page.getPixel(l.toInt(), fy.toInt())
            samples += page.getPixel(r.toInt(), fy.toInt())
        }
        return samples.sortedBy { MangaInk.luma(it) }[samples.size / 2] or (0xFF shl 24)
    }

    /**
     * The inside of the balloon the text sits in: the connected area of the balloon's own colour around the text,
     * found by flood fill from the text box. Null when it leaks out (text on art, sky, a panel): a closed balloon
     * never touches the search window or the page edge.
     */
    private fun balloonInterior(page: Bitmap, text: RectF, fill: Int): Interior? {
        val grow = max(max(text.width(), text.height()) * 2.5f, 160f)
        val wl = floor(max(0f, text.left - grow)).toInt()
        val wt = floor(max(0f, text.top - grow)).toInt()
        val wr = ceil(min(page.width.toFloat(), text.right + grow)).toInt()
        val wb = ceil(min(page.height.toFloat(), text.bottom + grow)).toInt()
        val ww = wr - wl
        val wh = wb - wt
        if (ww <= 8 || wh <= 8) return null
        val scale = min(1f, 480f / max(ww, wh))
        val w = max(8, (ww * scale).toInt())
        val h = max(8, (wh * scale).toInt())
        val crop = Bitmap.createBitmap(page, wl, wt, ww, wh)
        val small = Bitmap.createScaledBitmap(crop, w, h, false)
        val px = IntArray(w * h)
        small.getPixels(px, 0, w, 0, 0, w, h)
        // createBitmap and createScaledBitmap hand back their source when nothing changes: never recycle the page.
        if (small !== crop) small.recycle()
        if (crop !== page) crop.recycle()
        val sx = w.toFloat() / ww
        val sy = h.toFloat() / wh
        val bx0 = ((text.left - wl) * sx).toInt()
        val by0 = ((text.top - wt) * sy).toInt()
        val bx1 = ((text.right - wl) * sx).toInt()
        val by1 = ((text.bottom - wt) * sy).toInt()
        val seen = BooleanArray(w * h)
        val stack = IntArray(w * h)
        var top = 0
        for (y in max(0, by0) until min(h, by1 + 1)) {
            for (x in max(0, bx0) until min(w, bx1 + 1)) {
                if (MangaInk.distance(px[y * w + x], fill) < 90) {
                    seen[y * w + x] = true
                    stack[top++] = y * w + x
                }
            }
        }
        if (top == 0) return null
        var minX = w
        var maxX = 0
        var minY = h
        var maxY = 0
        val rowMin = IntArray(h) { w }
        val rowMax = IntArray(h) { -1 }
        while (top > 0) {
            val i = stack[--top]
            val x = i % w
            val y = i / w
            if (x < minX) minX = x
            if (x > maxX) maxX = x
            if (y < minY) minY = y
            if (y > maxY) maxY = y
            if (x < rowMin[y]) rowMin[y] = x
            if (x > rowMax[y]) rowMax[y] = x
            fun visit(nx: Int, ny: Int) {
                if (nx < 0 || nx >= w || ny < 0 || ny >= h) return
                val j = ny * w + nx
                if (!seen[j] && MangaInk.distance(px[j], fill) < 90) {
                    seen[j] = true
                    stack[top++] = j
                }
            }
            visit(x - 1, y)
            visit(x + 1, y)
            visit(x, y - 1)
            visit(x, y + 1)
        }
        if (!(minX > 1 && minY > 1 && maxX < w - 2 && maxY < h - 2)) return null
        val bw = maxX - minX + 1
        val bh = maxY - minY + 1
        var area = 0
        for (y in minY..maxY) if (rowMax[y] >= rowMin[y]) area += rowMax[y] - rowMin[y] + 1
        val rect = RectF(wl + minX / sx, wt + minY / sy, wl + minX / sx + bw / sx, wt + minY / sy + bh / sy)
        val sized = rect.width() <= text.width() * 3.2f + 40 && rect.height() <= text.height() * 4 + 40 &&
            rect.width() * rect.height() <= text.width() * text.height() * 14
        // OCR boxes are loose and text may touch the outline: most of the text box must be inside the flood's rows. A
        // flood that stays inside the text box is the inside of big outlined letters, not a balloon.
        val contains = { x: Float, y: Float ->
            val ix = ((x - wl) * sx).toInt()
            val iy = ((y - wt) * sy).toInt()
            iy in minY..maxY && ix >= rowMin[iy] && ix <= rowMax[iy]
        }
        var inText = 0
        var samples = 0
        for (gy in 0 until 8) {
            for (gx in 0 until 8) {
                samples++
                val sx8 = text.left + text.width() * (gx + 0.5f) / 8
                val sy8 = text.top + text.height() * (gy + 0.5f) / 8
                if (contains(sx8, sy8)) inText++
            }
        }
        if (inText < samples * 0.8) return null
        var outside = 0
        for (y in minY..maxY) {
            for (x in minX..maxX) {
                if (!seen[y * w + x]) continue
                val px = wl + (x + 0.5f) / sx
                val py = wt + (y + 0.5f) / sy
                if (px < text.left || px > text.right || py < text.top || py > text.bottom) outside++
            }
        }
        if (outside * 1.0 < text.width() * sx * text.height() * sy * 0.3) return null
        val shape = Path()
        val left = ArrayList<Pair<Float, Float>>()
        val right = ArrayList<Pair<Float, Float>>()
        for (y in minY..maxY) {
            if (rowMax[y] < rowMin[y]) continue
            val py = wt + (y + 0.5f) / sy
            left += (wl + (rowMin[y] + 0.5f) / sx) to py
            right += (wl + (rowMax[y] + 0.5f) / sx) to py
        }
        if (left.isNotEmpty()) {
            shape.moveTo(left.first().first, rect.top)
            left.forEach { shape.lineTo(it.first, it.second) }
            shape.lineTo(left.last().first, rect.bottom)
            shape.lineTo(right.last().first, rect.bottom)
            right.reversed().forEach { shape.lineTo(it.first, it.second) }
            shape.lineTo(right.first().first, rect.top)
            shape.close()
        }
        return Interior(rect, area.toDouble() / (bw * bh) < 0.9, shape, sized, contains)
    }

    /** A vertical Japanese balloon is tall and narrow; horizontal lettering needs a wider box, same centre. */
    private fun letteringBox(rect: RectF, vertical: Boolean, w: Int, h: Int): RectF {
        var width = rect.width()
        var height = rect.height()
        if (vertical) width = max(width, min(height * 0.7f, w * 0.3f))
        val padX = width * 0.06f + 3f
        val padY = height * 0.06f + 3f
        val cx = rect.centerX()
        val cy = rect.centerY()
        return RectF(
            (cx - width / 2 - padX).coerceAtLeast(0f),
            (cy - height / 2 - padY).coerceAtLeast(0f),
            (cx + width / 2 + padX).coerceAtMost(w.toFloat()),
            (cy + height / 2 + padY).coerceAtMost(h.toFloat()),
        )
    }

    private fun charWidthRatio(text: String): Double = when {
        text.any { it.code in 0x3040..0x9FFF || it.code in 0xAC00..0xD7A3 } -> 1.0
        TranslationManga.isRtl(text.codePointAt(0)) || text.any { TranslationManga.isRtl(it.code) } -> 0.5
        else -> 0.52
    }

    private fun letter(
        canvas: Canvas,
        text: String,
        box: RectF,
        color: Int,
        strokeColor: Int?,
        strokeScale: Float,
        font: String,
        pageW: Int,
        originalSize: Int?,
        fixedSize: Int,
    ) {
        val rtl = text.any { TranslationManga.isRtl(it.code) }
        val minSize = max(8, (pageW * 0.012).roundToInt())
        val maxSize = if (fixedSize > 0) {
            max(minSize, (fixedSize * pageW / 390f).roundToInt())
        } else {
            max(minSize, min((pageW * 0.06).roundToInt(), originalSize ?: Int.MAX_VALUE))
        }
        val fit = TranslationManga.fitText(
            TranslationFitInput(
                width = box.width().toDouble(),
                height = box.height().toDouble(),
                text = text,
                charWidthRatio = charWidthRatio(text),
                lineHeight = 1.15,
                padding = 0.04,
                minSize = minSize,
                maxSize = maxSize,
            ),
        )
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = typeface(font)
            this.color = color
        }
        val innerW = max(1, (box.width() * 0.92f).toInt())
        val innerH = box.height() * 0.92f
        var size = fit.fontSize.toFloat()
        fun build(p: TextPaint) = StaticLayout.Builder.obtain(text, 0, text.length, p, innerW)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(if (rtl) TextDirectionHeuristics.RTL else TextDirectionHeuristics.FIRSTSTRONG_LTR)
            .setLineSpacing(0f, 1.05f)
            .setIncludePad(false)
            .build()
        var layout: StaticLayout
        while (true) {
            paint.textSize = size
            layout = build(paint)
            if (layout.height <= innerH || size <= minSize) break
            size -= max(1f, size * 0.06f)
        }
        canvas.save()
        canvas.translate(box.left + (box.width() - innerW) / 2f, box.centerY() - layout.height / 2f)
        if (strokeColor != null) {
            val outline = TextPaint(paint).apply {
                style = Paint.Style.STROKE
                // The original's outline width relative to its letters, carried to the translation's size.
                strokeWidth = (strokeScale * 2 * size * 1.1f).clampTo(2f, size * 0.3f)
                strokeJoin = Paint.Join.ROUND
                this.color = strokeColor
            }
            build(outline).draw(canvas)
        }
        layout.draw(canvas)
        canvas.restore()
    }
}

/** coerceIn that tolerates bounds crossed by float rounding or a room smaller than the box: takes their middle. */
private fun Float.clampTo(lo: Float, hi: Float): Float = if (hi < lo) (lo + hi) / 2f else coerceIn(lo, hi)
