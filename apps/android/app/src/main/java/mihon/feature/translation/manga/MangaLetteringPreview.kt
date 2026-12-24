package mihon.feature.translation.manga

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import yorin.core.translation.TranslationBalloon
import yorin.core.translation.TranslationOcrLine
import yorin.core.translation.TranslationPage

/** A sample balloon, drawn and then lettered by the real lettering code, so settings show what they do. */
object MangaLetteringPreview {
    private const val W = 400
    private const val H = 260

    private val columns = listOf("今日は", "いい天気", "ですね")

    private fun sample(): Bitmap {
        val bmp = Bitmap.createBitmap(W, H, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.drawRect(
            0f,
            0f,
            W.toFloat(),
            H.toFloat(),
            Paint().apply {
                shader =
                    LinearGradient(
                        0f,
                        0f,
                        W.toFloat(),
                        H.toFloat(),
                        0xFFE9E0D0.toInt(),
                        0xFFC9BFAC.toInt(),
                        Shader.TileMode.CLAMP,
                    )
            },
        )
        val oval = RectF(40f, 30f, 360f, 230f)
        c.drawOval(oval, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE })
        c.drawOval(
            oval,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 4f
                color = Color.BLACK
            },
        )
        val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            textSize = 30f
            typeface = Typeface.DEFAULT
            textAlign = Paint.Align.CENTER
        }
        columns.forEachIndexed { i, text ->
            c.drawText(text, W / 2f, 95f + i * 40f, ink)
        }
        return bmp
    }

    /** The sample as drawn, and the same page lettered with [style]. */
    fun render(style: MangaStyle, translated: String): Pair<Bitmap, Bitmap> {
        val original = sample()
        val line = { i: Int ->
            TranslationOcrLine(
                (W / 2 - 60) / W.toDouble(),
                (70 + i * 40) / H.toDouble(),
                120 / W.toDouble(),
                30 / H.toDouble(),
                columns[i],
                1.0,
            )
        }
        val lines = columns.indices.map(line)
        val page = TranslationPage(W.toDouble(), H.toDouble(), lines)
        val balloon = TranslationBalloon(
            1,
            (W / 2 - 60) / W.toDouble(),
            70 / H.toDouble(),
            120 / W.toDouble(),
            (3 * 40) / H.toDouble(),
            lines.indices.toList(),
            columns.joinToString(" "),
            false,
        )
        return original to MangaLettering.render(original, listOf(balloon to translated), style, page)
    }
}
