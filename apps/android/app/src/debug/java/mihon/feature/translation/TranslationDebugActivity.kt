package mihon.feature.translation

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Bundle
import android.util.Log
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.translation.manga.MangaOcr
import mihon.feature.translation.manga.MangaPageTranslator
import mihon.feature.translation.manga.MangaStyle
import yorin.core.translation.TranslationReadingMode
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Locale

/**
 * Debug only: draws a test page with Japanese (vertical) and English balloons, then runs the pictures pipeline on it
 * and shows the page before and after. Extras: `mode` (online, device or key), `to` (target language),
 * `from` (source language), `font`, `case`, `page` (`manhwa`, `touching`, `joined`, `overrun`, `captions` or `tonetext` test pages).
 *
 * adb shell am start -n app.yorin.friends.debug/mihon.feature.translation.TranslationDebugActivity --es to ar
 */
class TranslationDebugActivity : androidx.activity.ComponentActivity() {

    /** A colour manhwa page: pink balloon, gradient narration box, outlined letters on art, balloon over hatching. */
    private fun manhwaPage(): Bitmap {
        val bmp = Bitmap.createBitmap(800, 1200, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawRect(
            0f,
            0f,
            800f,
            1200f,
            Paint().apply {
                shader = LinearGradient(
                    0f,
                    0f,
                    0f,
                    1200f,
                    Color.rgb(59, 43, 79),
                    Color.rgb(217, 115, 51),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        val hatch = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(90, 26, 26, 26)
            strokeWidth = 3f
        }
        for (i in -400 until 800 step 14) c.drawLine(i.toFloat(), 860f, i + 340f, 1200f, hatch)
        fun lines(text: String, cx: Float, cy: Float, size: Float, color: Int, stroke: Int? = null) {
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = size
                typeface = Typeface.create("sans-serif", Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val rows = text.split("\n")
            rows.forEachIndexed { i, row ->
                val y = cy + (i - (rows.size - 1) / 2f) * size * 1.2f + size * 0.35f
                if (stroke != null) {
                    p.style = Paint.Style.STROKE
                    p.strokeWidth = size * 0.12f
                    p.color = stroke
                    c.drawText(row, cx, y, p)
                }
                p.style = Paint.Style.FILL
                p.color = color
                c.drawText(row, cx, y, p)
            }
        }
        val pink = RectF(60f, 70f, 460f, 290f)
        c.drawOval(pink, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(255, 217, 230) })
        c.drawOval(
            pink,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 4f
                color = Color.rgb(194, 84, 128)
            },
        )
        lines("YOU CAME BACK?\nAFTER ALL THIS TIME?", pink.centerX(), pink.centerY(), 28f, Color.rgb(115, 20, 51))
        val box = RectF(380f, 360f, 760f, 530f)
        c.drawRect(
            box,
            Paint().apply {
                shader = LinearGradient(
                    0f,
                    box.top,
                    0f,
                    box.bottom,
                    Color.rgb(26, 20, 51),
                    Color.rgb(77, 51, 128),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        lines("THAT NIGHT, THE\nSWORD CLAN RETURNED.", box.centerX(), box.centerY(), 26f, Color.rgb(245, 235, 255))
        lines("WAIT!", 280f, 670f, 96f, Color.WHITE, Color.BLACK)
        val white = RectF(380f, 900f, 740f, 1100f)
        c.drawOval(white, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
        c.drawOval(
            white,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 4f
                color = Color.BLACK
            },
        )
        lines("I WON'T LOSE\nTHIS TIME.", white.centerX(), white.centerY(), 30f, Color.BLACK)
        return bmp
    }

    /**
     * Narration on screentone, as in many scanned manga: two halftone-dot grey boxes with black letters in a white
     * outline (the second darkens towards the bottom; the first ends with a short "..." line), and free text on white.
     */
    private fun captionsPage(): Bitmap {
        val bmp = Bitmap.createBitmap(800, 1200, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(Color.WHITE)
        val border = Paint().apply {
            style = Paint.Style.STROKE
            strokeWidth = 6f
            color = Color.BLACK
        }
        c.drawRect(20f, 20f, 780f, 580f, border)
        c.drawRect(20f, 600f, 780f, 1180f, border)
        c.drawPath(
            android.graphics.Path().apply {
                moveTo(60f, 1180f)
                lineTo(260f, 1060f)
                lineTo(520f, 1100f)
                lineTo(640f, 1180f)
                close()
            },
            Paint().apply { color = Color.rgb(31, 31, 31) },
        )
        fun halftone(r: RectF, radius: (Float) -> Float) {
            c.save()
            c.clipRect(r)
            c.drawRect(r, Paint().apply { color = Color.WHITE })
            val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK }
            var y = r.top
            var row = 0
            while (y < r.bottom + 5) {
                var x = r.left + if (row % 2 == 0) 0f else 2.5f
                val rad = radius((y - r.top) / r.height())
                while (x < r.right + 5) {
                    c.drawCircle(x, y, rad, dot)
                    x += 5f
                }
                y += 5f
                row++
            }
            c.restore()
        }
        fun outlined(text: String, rect: RectF, size: Float, halo: Boolean = true) {
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = size
                typeface = Typeface.create("sans-serif", Typeface.BOLD)
                textAlign = Paint.Align.CENTER
            }
            val rows = text.split("\n")
            val step = size * 1.2f
            rows.forEachIndexed { i, row ->
                val y = rect.centerY() + (i - (rows.size - 1) / 2f) * step + size * 0.35f
                if (halo) {
                    p.style = Paint.Style.STROKE
                    p.strokeWidth = size * 0.22f
                    p.color = Color.WHITE
                    c.drawText(row, rect.centerX(), y, p)
                }
                p.style = Paint.Style.FILL
                p.color = Color.BLACK
                c.drawText(row, rect.centerX(), y, p)
            }
        }
        halftone(RectF(480f, 120f, 730f, 450f)) { 1.9f }
        halftone(RectF(110f, 700f, 440f, 1100f)) { t -> 1.4f + 1.3f * t }
        outlined("My\nroom from\na couple\nyears ago", RectF(490f, 150f, 720f, 380f), 30f)
        outlined("...", RectF(490f, 382f, 720f, 412f), 22f)
        outlined(
            "It wasn't that\nlong ago, not\nenough to make\nme forget the\ndays I spent here.",
            RectF(120f, 760f, 430f, 1020f),
            30f,
        )
        outlined("I'm back in\nthis town.", RectF(120f, 260f, 380f, 350f), 28f, halo = false)
        return bmp
    }

    /**
     * Letters on page-wide halftone with no box, walled in by a thin frame a few pixels around them (as outlined
     * letters wall in their own text box): that flood is not a balloon, the text gets a flat patch.
     */
    private fun toneTextPage(): Bitmap {
        val bmp = Bitmap.createBitmap(800, 700, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(Color.WHITE)
        val dot = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK }
        var row = 0
        var y = 0f
        while (y < 700f) {
            var x = if (row % 2 == 0) 0f else 2.5f
            while (x < 800f) {
                c.drawCircle(x, y, 1.9f, dot)
                x += 5f
            }
            y += 5f
            row++
        }
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = 34f
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }
        val frame = Paint().apply {
            style = Paint.Style.STROKE
            strokeWidth = 3f
            color = Color.BLACK
        }
        val inner = RectF(235f, 262f, 565f, 360f)
        c.drawRect(inner, Paint().apply { color = Color.WHITE })
        c.drawRect(inner, frame)
        listOf("It wasn't that long ago," to 300f, "not enough to forget." to 345f).forEach { (t, y0) ->
            p.style = Paint.Style.FILL
            p.color = Color.BLACK
            c.drawText(t, 400f, y0, p)
        }
        return bmp
    }

    /** Two overlapping white circles with a two-line text low in the first and high in the second. */
    private fun touchingPage(): Bitmap {
        val bmp = Bitmap.createBitmap(800, 900, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(Color.rgb(120, 150, 200))
        val a = RectF(90f, 80f, 450f, 440f)
        val b = RectF(330f, 330f, 690f, 690f)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 4f
            color = Color.BLACK
        }
        c.drawOval(a, fill)
        c.drawOval(a, rim)
        c.drawOval(b, fill)
        c.drawOval(b, rim)
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = 28f
            textAlign = Paint.Align.CENTER
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
        }
        c.drawText("WHERE DID YOU", 230f, 330f, ink)
        c.drawText("GO LAST NIGHT?", 230f, 364f, ink)
        c.drawText("I WAS JUST", 520f, 440f, ink)
        c.drawText("TAKING A WALK.", 520f, 474f, ink)
        return bmp
    }

    /** Two overlapping circles drawn as one shape: text lower left in the first, upper right in the second. */
    private fun joinedPage(): Bitmap {
        val bmp = Bitmap.createBitmap(800, 900, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(Color.rgb(120, 150, 200))
        val a = RectF(90f, 80f, 450f, 440f)
        val b = RectF(330f, 330f, 690f, 690f)
        val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 8f
            color = Color.BLACK
        }
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        c.drawOval(a, rim)
        c.drawOval(b, rim)
        c.drawOval(a, fill)
        c.drawOval(b, fill)
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = 28f
            textAlign = Paint.Align.CENTER
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
        }
        c.drawText("WHERE DID YOU", 230f, 330f, ink)
        c.drawText("GO LAST NIGHT?", 230f, 364f, ink)
        c.drawText("I WAS JUST", 520f, 440f, ink)
        c.drawText("TAKING A WALK.", 520f, 474f, ink)
        return bmp
    }

    /** Ellipses (flat, then gradient) whose text overruns the left outline. */
    private fun overrunPage(): Bitmap {
        val bmp = Bitmap.createBitmap(800, 900, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(Color.rgb(120, 150, 200))
        val rim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 5f
            color = Color.BLACK
        }
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = 30f
            textAlign = Paint.Align.CENTER
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
        }
        val flat = RectF(160f, 80f, 560f, 330f)
        c.drawOval(flat, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
        c.drawOval(flat, rim)
        c.drawText("I TOLD YOU TO STAY AWAY", 360f, 195f, ink)
        c.drawText("FROM THE VILLAGE!", 360f, 235f, ink)
        val grad = RectF(160f, 480f, 560f, 730f)
        c.drawOval(
            grad,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f,
                    grad.top,
                    0f,
                    grad.bottom,
                    Color.rgb(255, 230, 190),
                    Color.rgb(240, 170, 120),
                    Shader.TileMode.CLAMP,
                )
            },
        )
        c.drawOval(grad, rim)
        c.drawText("I TOLD YOU TO STAY AWAY", 360f, 595f, ink)
        c.drawText("FROM THE VILLAGE!", 360f, 635f, ink)
        return bmp
    }

    private fun testPage(): Bitmap {
        val bmp = Bitmap.createBitmap(900, 1300, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawColor(Color.rgb(250, 250, 250))
        val art = Paint().apply { color = Color.rgb(120, 150, 200) }
        c.drawRect(40f, 40f, 860f, 600f, art)
        c.drawRect(40f, 640f, 860f, 1260f, Paint().apply { color = Color.rgb(200, 160, 120) })
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 4f
            color = Color.BLACK
        }
        val white = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = 32f
            typeface = Typeface.DEFAULT
        }
        // Balloon 1 (manga reading order: right first): vertical Japanese, three columns
        val b1 = RectF(560f, 90f, 820f, 480f)
        c.drawOval(b1, white)
        c.drawOval(b1, line)
        val columns = listOf("おはようございます", "今日はいい天気ですね", "散歩に行きましょう")
        columns.forEachIndexed { i, col ->
            col.forEachIndexed { j, ch ->
                c.drawText(ch.toString(), 735f - i * 44f, 160f + j * 36f, ink)
            }
        }
        // Balloon 2: horizontal Japanese, left
        val b2 = RectF(90f, 150f, 450f, 330f)
        c.drawOval(b2, white)
        c.drawOval(b2, line)
        c.drawText("はい、行きましょう！", 150f, 235f, ink)
        c.drawText("お弁当も持ちます。", 150f, 285f, ink)
        // Balloon 3: English in the lower panel
        val b3 = RectF(120f, 720f, 520f, 960f)
        c.drawOval(b3, white)
        c.drawOval(b3, line)
        c.drawText("Where is the library?", 175f, 820f, ink)
        c.drawText("I would like to read.", 175f, 870f, ink)
        // Balloon 4: caption box
        c.drawRect(500f, 1060f, 840f, 1220f, white)
        c.drawRect(500f, 1060f, 840f, 1220f, line)
        c.drawText("The next morning...", 525f, 1150f, ink)
        return bmp
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val service = appGraph.translationService
        val mode = intent.getStringExtra("mode") ?: "online"
        val to = intent.getStringExtra("to") ?: "en"
        val from = intent.getStringExtra("from") ?: "auto"
        val font = intent.getStringExtra("font") ?: ""
        val case = intent.getStringExtra("case") ?: "auto"
        val original = when (intent.getStringExtra("page")) {
            "manhwa" -> manhwaPage()
            "touching" -> touchingPage()
            "joined" -> joinedPage()
            "overrun" -> overrunPage()
            "captions" -> captionsPage()
            "tonetext" -> toneTextPage()
            else -> testPage()
        }
        val png = ByteArrayOutputStream().also { original.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
        val status = TextView(this).apply {
            text = "Translating ($mode, $from -> $to)..."
            textSize = 16f
        }
        val before = ImageView(this).apply {
            setImageBitmap(original)
            adjustViewBounds = true
        }
        val after = ImageView(this).apply { adjustViewBounds = true }
        setContentView(
            ScrollView(this).apply {
                addView(
                    LinearLayout(this@TranslationDebugActivity).apply {
                        orientation = LinearLayout.VERTICAL
                        addView(status)
                        addView(after)
                        addView(before)
                    },
                )
            },
        )
        lifecycleScope.launch {
            val dir = File(cacheDir, "translation/debug-pages").also { it.deleteRecursively() }
            val translator = MangaPageTranslator(service, MangaOcr(), dir)
            val config = service.config(mode, from, to)
            val started = System.currentTimeMillis()
            val result = translator.translate(
                pageKey = "debug:$mode:$from:$to",
                source = { ByteArrayInputStream(png) },
                config = config,
                style = MangaStyle(font, case, TranslationReadingMode.MANGA, Locale.forLanguageTag(to)),
                accurate = true,
                minConfidence = 0.4f,
            )
            val took = System.currentTimeMillis() - started
            val file = result.file
            status.text =
                "balloons=${result.balloons} noText=${result.noText} failure=${result.failure?.message} took=${took}ms"
            Log.i("YorinTranslate", status.text.toString())
            val srt = "1\n00:00:01,000 --> 00:00:03,000\n<i>Good morning, friends.</i>\n\n" +
                "2\n00:00:03,500 --> 00:00:06,000\n{\\an8}Where is the library?\nIt is near the river.\n"
            var subtitle = ""
            SubtitleTranslations(service.engine, filesDir).translate(srt, 0, config) { subtitle = it.text }
            Log.i("YorinTranslate", "subtitle result:\n$subtitle")
            status.text = status.text.toString() + "\n" + subtitle
            if (file != null) {
                after.setImageBitmap(android.graphics.BitmapFactory.decodeFile(file.path))
                file.copyTo(File(getExternalFilesDir(null), "translated-$to.webp"), overwrite = true)
            }
        }
    }
}
