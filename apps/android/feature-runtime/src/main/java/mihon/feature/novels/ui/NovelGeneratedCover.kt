package mihon.feature.novels.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.colorspace.ColorSpaces
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.manga.components.MangaCover
import kotlin.math.cos
import kotlin.math.sin

/** The generated cover of a novel with none, as desktop's poster draws it (`ds/components/poster.ts`). */
object GeneratedCover {
    /** A stable hue (0..359) from a title (FNV-1a over its code points), so a coverless novel keeps its colours. */
    fun hue(title: String): Int {
        var h = 0x811c9dc5L
        title.trim().lowercase().codePoints().forEach { cp ->
            h = h xor cp.toLong()
            h = (h * 0x01000193L) and 0xFFFFFFFFL
        }
        return (h % 360).toInt()
    }

    /** The title as set on the cover: single spaces, at most 70 characters. */
    fun title(title: String): String {
        val t = title.replace(Regex("\\s+"), " ").trim()
        return if (t.length <= 70) t else "${t.take(69).trimEnd()}…"
    }

    /** An OKLCH colour (lightness, chroma, hue in degrees). */
    internal fun oklch(l: Float, c: Float, hue: Float, alpha: Float = 1f): Color {
        val radians = Math.toRadians(hue.toDouble())
        return Color(l, (c * cos(radians)).toFloat(), (c * sin(radians)).toFloat(), alpha, ColorSpaces.Oklab)
    }
}

@Composable
private fun newsreader(): FontFamily {
    val assets = LocalContext.current.assets
    return remember(assets) {
        FontFamily(
            Font(
                path = "novel-fonts/Newsreader.ttf",
                assetManager = assets,
                weight = FontWeight.Medium,
                variationSettings = FontVariation.Settings(FontVariation.weight(500)),
            ),
        )
    }
}

/** The title in Newsreader on a calm gradient taken from its hash. */
@Composable
fun GeneratedNovelCover(title: String, modifier: Modifier = Modifier) {
    val hue = GeneratedCover.hue(title).toFloat()
    val top = GeneratedCover.oklch(0.4f, 0.06f, hue)
    val bottom = GeneratedCover.oklch(0.24f, 0.045f, hue + 35f)
    val glow = GeneratedCover.oklch(0.5f, 0.07f, hue, 0.55f)
    Box(
        modifier = modifier
            .aspectRatio(MangaCover.Book.ratio)
            .clip(RoundedCornerShape(8.dp))
            .background(Brush.linearGradient(listOf(top, bottom), Offset.Zero, Offset.Infinite))
            .drawBehind {
                drawRect(
                    Brush.radialGradient(
                        listOf(glow, Color.Transparent),
                        center = Offset(size.width * 0.15f, 0f),
                        radius = size.width * 1.1f,
                    ),
                )
            }
            .padding(horizontal = 10.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = GeneratedCover.title(title),
            fontFamily = newsreader(),
            fontWeight = FontWeight.Medium,
            fontSize = 14.sp,
            lineHeight = 17.sp,
            textAlign = TextAlign.Center,
            maxLines = 6,
            overflow = TextOverflow.Ellipsis,
            color = Color.White.copy(alpha = 0.94f),
        )
    }
}
