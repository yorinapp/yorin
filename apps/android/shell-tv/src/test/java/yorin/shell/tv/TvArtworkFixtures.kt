package yorin.shell.tv

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import kotlin.math.cos
import kotlin.math.sin

/**
 * Deterministic procedural poster and backdrop bitmaps for TV Roborazzi visual tests so every screenshot renders
 * realistic cinema artwork with zero network access.
 */
object TvArtworkFixtures {

    data class Palette(
        val top: Int,
        val mid: Int,
        val bottom: Int,
        val accent: Int,
        val silhouette: Int,
        val title: String,
        val subtitle: String,
        val seed: Int,
    )

    val MangaPalettes = listOf(
        Palette(
            0xFF1A0F2E.toInt(),
            0xFF4A1D5E.toInt(),
            0xFF0E0B16.toInt(),
            0xFFFF6B9D.toInt(),
            0xFF090611.toInt(),
            "KAGURABACHI",
            "Ch. 64",
            1,
        ),
        Palette(
            0xFF0A1F2E.toInt(),
            0xFF1B526E.toInt(),
            0xFF08121B.toInt(),
            0xFF48D1CC.toInt(),
            0xFF050E15.toInt(),
            "FRIEREN",
            "Ch. 138",
            2,
        ),
        Palette(
            0xFF2B110E.toInt(),
            0xFF7D2E1C.toInt(),
            0xFF120807.toInt(),
            0xFFFFA94D.toInt(),
            0xFF0B0404.toInt(),
            "BERSERK",
            "Ch. 378",
            3,
        ),
        Palette(
            0xFF0F2418.toInt(),
            0xFF285C3A.toInt(),
            0xFF08140C.toInt(),
            0xFF74E39A.toInt(),
            0xFF050E08.toInt(),
            "VINLAND SAGA",
            "Ch. 216",
            4,
        ),
        Palette(
            0xFF1F1638.toInt(),
            0xFF3E2D78.toInt(),
            0xFF0C0A1C.toInt(),
            0xFFA594FF.toInt(),
            0xFF070512.toInt(),
            "DANDADAN",
            "Ch. 184",
            5,
        ),
        Palette(
            0xFF261C0A.toInt(),
            0xFF6B4C18.toInt(),
            0xFF140F06.toInt(),
            0xFFFFD166.toInt(),
            0xFF0D0903.toInt(),
            "DUNGEON MESHI",
            "Ch. 97",
            6,
        ),
        Palette(
            0xFF0D1E30.toInt(),
            0xFF254B73.toInt(),
            0xFF07101A.toInt(),
            0xFF64B5F6.toInt(),
            0xFF040A12.toInt(),
            "VAGABOND",
            "Ch. 327",
            7,
        ),
        Palette(
            0xFF2A0D20.toInt(),
            0xFF691E4D.toInt(),
            0xFF140710.toInt(),
            0xFFFF7EB6.toInt(),
            0xFF0B0308.toInt(),
            "MONSTER",
            "Ch. 162",
            8,
        ),
    )

    val CinemaPalettes = listOf(
        Palette(
            0xFF120E24.toInt(),
            0xFF372463.toInt(),
            0xFF080712.toInt(),
            0xFFFF4D8D.toInt(),
            0xFF07050F.toInt(),
            "CYBERPUNK",
            "2022",
            11,
        ),
        Palette(
            0xFF0B1C26.toInt(),
            0xFF1C4A5E.toInt(),
            0xFF061017.toInt(),
            0xFF38BDF8.toInt(),
            0xFF040B10.toInt(),
            "DUNE: PART TWO",
            "2024",
            12,
        ),
        Palette(
            0xFF261409.toInt(),
            0xFF703B14.toInt(),
            0xFF120A05.toInt(),
            0xFFF59E0B.toInt(),
            0xFF0A0603.toInt(),
            "SHOGUN",
            "2024",
            13,
        ),
        Palette(
            0xFF132219.toInt(),
            0xFF2A593F.toInt(),
            0xFF09120D.toInt(),
            0xFF34D399.toInt(),
            0xFF050C08.toInt(),
            "ANDOR",
            "2025",
            14,
        ),
        Palette(
            0xFF240F1C.toInt(),
            0xFF5C1E3F.toInt(),
            0xFF11070D.toInt(),
            0xFFF472B6.toInt(),
            0xFF0A0408.toInt(),
            "ARCANE",
            "2024",
            15,
        ),
        Palette(
            0xFF0E162B.toInt(),
            0xFF22366E.toInt(),
            0xFF070B17.toInt(),
            0xFF818CF8.toInt(),
            0xFF040710.toInt(),
            "SEVERANCE",
            "2025",
            16,
        ),
    )

    private val cache = HashMap<String, Bitmap>()

    fun poster(palette: Palette): Bitmap = cache.getOrPut("poster:${palette.seed}") {
        renderArt(width = 300, height = 450, palette = palette, wide = false)
    }

    fun still(palette: Palette): Bitmap = cache.getOrPut("still:${palette.seed}") {
        renderArt(width = 480, height = 270, palette = palette, wide = true)
    }

    fun backdrop(palette: Palette): Bitmap = cache.getOrPut("backdrop:${palette.seed}") {
        renderArt(width = 960, height = 540, palette = palette, wide = true, includeText = false)
    }

    private fun renderArt(
        width: Int,
        height: Int,
        palette: Palette,
        wide: Boolean,
        includeText: Boolean = true,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)

        // Rich atmospheric sky gradient
        paint.shader = LinearGradient(
            0f,
            0f,
            width * 0.4f,
            height.toFloat(),
            intArrayOf(palette.top, palette.mid, palette.bottom),
            floatArrayOf(0f, 0.55f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
        paint.shader = null

        // Luminous orb / moon positioned in the upper right (cinema focal point)
        val orbX = width * if (wide) 0.72f else 0.62f
        val orbY = height * 0.30f
        val orbR = minOf(width, height) * if (wide) 0.34f else 0.30f
        paint.shader = RadialGradient(
            orbX,
            orbY,
            orbR * 1.9f,
            intArrayOf(palette.accent, (palette.accent and 0x00FFFFFF) or 0x44000000, 0x00000000),
            floatArrayOf(0f, 0.42f, 1f),
            Shader.TileMode.CLAMP,
        )
        canvas.drawCircle(orbX, orbY, orbR * 1.9f, paint)
        paint.shader = null

        paint.color = 0xEEFFF7F2.toInt()
        canvas.drawCircle(orbX, orbY, orbR * 0.48f, paint)

        // Subtle diagonal light rays / manga speed accents
        paint.color = (palette.accent and 0x00FFFFFF) or 0x26000000
        paint.strokeWidth = if (wide) 3f else 2f
        for (i in 0 until 7) {
            val angle = Math.toRadians((palette.seed * 19 + i * 24).toDouble())
            val dx = (cos(angle) * width * 0.8f).toFloat()
            val dy = (sin(angle) * height * 0.8f).toFloat()
            canvas.drawLine(orbX, orbY, orbX + dx, orbY + dy, paint)
        }

        // Layered mountain / architecture silhouettes
        val backPath = Path().apply {
            moveTo(0f, height.toFloat())
            val steps = 8
            for (i in 0..steps) {
                val x = width * i / steps.toFloat()
                val peak = ((i * 37 + palette.seed * 53) % 100) / 100f
                val y = height * (0.56f + peak * 0.16f)
                lineTo(x, y)
            }
            lineTo(width.toFloat(), height.toFloat())
            close()
        }
        paint.color = (palette.silhouette and 0x00FFFFFF) or 0xB8000000.toInt()
        canvas.drawPath(backPath, paint)

        val frontPath = Path().apply {
            moveTo(0f, height.toFloat())
            val steps = 6
            for (i in 0..steps) {
                val x = width * i / steps.toFloat()
                val peak = ((i * 59 + palette.seed * 29) % 100) / 100f
                val y = height * (0.68f + peak * 0.14f)
                lineTo(x, y)
            }
            lineTo(width.toFloat(), height.toFloat())
            close()
        }
        paint.color = palette.silhouette
        canvas.drawPath(frontPath, paint)

        // Foreground figure / temple silhouette for visual storytelling
        val figX = width * if (wide) 0.68f else 0.50f
        val figBase = height * 0.84f
        paint.color = palette.silhouette
        canvas.drawRoundRect(
            RectF(figX - width * 0.06f, figBase - height * 0.24f, figX + width * 0.06f, figBase),
            12f,
            12f,
            paint,
        )
        canvas.drawCircle(figX, figBase - height * 0.28f, minOf(width, height) * 0.055f, paint)

        // Accent rim highlight
        paint.color = (palette.accent and 0x00FFFFFF) or 0xAA000000.toInt()
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 3f
        canvas.drawLine(0f, height * 0.99f, width.toFloat(), height * 0.99f, paint)
        paint.style = Paint.Style.FILL

        if (includeText && !wide) {
            // Subtle bottom cover scrim + bold editorial cover title
            paint.shader = LinearGradient(
                0f,
                height * 0.66f,
                0f,
                height.toFloat(),
                0x00000000,
                0xDD08080D.toInt(),
                Shader.TileMode.CLAMP,
            )
            canvas.drawRect(0f, height * 0.66f, width.toFloat(), height.toFloat(), paint)
            paint.shader = null

            paint.color = 0xFFFFFFFF.toInt()
            paint.typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            paint.textSize = width * 0.11f
            canvas.drawText(palette.title.take(12), width * 0.08f, height * 0.86f, paint)

            paint.color = palette.accent
            paint.textSize = width * 0.065f
            canvas.drawText(palette.subtitle, width * 0.08f, height * 0.93f, paint)
        }

        return bitmap
    }
}
