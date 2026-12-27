package mihon.feature.translation.manga

import android.graphics.Bitmap
import com.google.android.gms.tasks.Task
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.suspendCancellableCoroutine
import yorin.core.translation.TranslationLanguages
import yorin.core.translation.TranslationOcrLine
import yorin.core.translation.TranslationPage
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.roundToInt

/** ML Kit text recognition on a page image: line boxes normalised to 0…1, ready for `TranslationManga.balloons`. */
class MangaOcr {
    enum class Script { LATIN, JAPANESE, KOREAN, CHINESE, DEVANAGARI }

    private val recognizers = mutableMapOf<Script, TextRecognizer>()

    private fun recognizer(script: Script): TextRecognizer = recognizers.getOrPut(script) {
        when (script) {
            Script.LATIN -> TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            Script.JAPANESE -> TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
            Script.KOREAN -> TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
            Script.CHINESE -> TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
            Script.DEVANAGARI -> TextRecognition.getClient(DevanagariTextRecognizerOptions.Builder().build())
        }
    }

    /** The recognizer for the From language; Detect starts with Japanese, which reads Latin too (see [recognize]). */
    fun scriptFor(from: String): Script = when (from) {
        "ja" -> Script.JAPANESE
        "ko" -> Script.KOREAN
        "zh-Hans", "zh-Hant" -> Script.CHINESE
        "hi" -> Script.DEVANAGARI
        TranslationLanguages.AUTO -> Script.JAPANESE
        else -> Script.LATIN
    }

    /**
     * Reads [bitmap]. [accurate] keeps up to 2,400 px on the long side, fast 1,300. Tall pages (webtoons) go in strips
     * so the recognizer never sees an image it can't take. With Detect, a page with no kana but Hangul or only Han
     * characters is read again with the Korean or Chinese recognizer.
     */
    suspend fun recognize(bitmap: Bitmap, from: String, accurate: Boolean): TranslationPage {
        val script = scriptFor(from)
        var page = read(bitmap, script, accurate)
        if (from == TranslationLanguages.AUTO) {
            val text = page.lines.joinToString("") { it.text }
            val retry = when {
                text.any { it in '가'..'힣' } -> Script.KOREAN
                text.any { it in '一'..'鿿' } && text.none { it in '぀'..'ヿ' } -> Script.CHINESE
                else -> null
            }
            if (retry != null) page = read(bitmap, retry, accurate)
        }
        return page
    }

    private suspend fun read(bitmap: Bitmap, script: Script, accurate: Boolean): TranslationPage {
        // Webtoon strips are many times taller than wide: scaling by the long side would shrink their text away,
        // so the width sets the scale and tall pages are read in overlapping strips about 1.5× as tall as wide.
        val limit = if (accurate) 1600 else 1000
        val scale = (limit.toFloat() / bitmap.width).coerceAtMost(1f)
        val scaled = if (scale < 1f) {
            Bitmap.createScaledBitmap(
                bitmap,
                (bitmap.width * scale).roundToInt().coerceAtLeast(1),
                (bitmap.height * scale).roundToInt().coerceAtLeast(1),
                true,
            )
        } else {
            bitmap
        }
        val w = scaled.width
        val h = scaled.height
        val strip = if (h > w * 15 / 8) w * 3 / 2 else h
        val step = if (strip < h) strip - strip / 5 else h
        val lines = mutableListOf<TranslationOcrLine>()
        var y = 0
        while (y < h) {
            val height = minOf(strip, h - y)
            val part = if (y == 0 && height == h) scaled else Bitmap.createBitmap(scaled, 0, y, w, height)
            val text = recognizer(script).process(InputImage.fromBitmap(part, 0)).await()
            val earlier = lines.toList()
            for (block in text.textBlocks) {
                for (line in block.lines) {
                    val box = line.boundingBox ?: continue
                    val read = TranslationOcrLine(
                        x = box.left.toDouble() / w,
                        y = (box.top + y).toDouble() / h,
                        w = box.width().toDouble() / w,
                        h = box.height().toDouble() / h,
                        text = line.text,
                        confidence = line.confidence.toDouble(),
                    )
                    // A line in the overlap is read by both strips: keep the earlier strip's copy.
                    if (earlier.none { overlap(it, read) > 0.4 }) lines += read
                }
            }
            if (part !== scaled) part.recycle()
            if (y + height >= h) break
            y += step
        }
        if (scaled !== bitmap) scaled.recycle()
        return TranslationPage(bitmap.width.toDouble(), bitmap.height.toDouble(), lines)
    }

    /** Intersection over the smaller box, so a line cut by a strip edge still matches its whole copy. */
    private fun overlap(a: TranslationOcrLine, b: TranslationOcrLine): Double {
        val w = minOf(a.x + a.w, b.x + b.w) - maxOf(a.x, b.x)
        val h = minOf(a.y + a.h, b.y + b.h) - maxOf(a.y, b.y)
        if (w <= 0 || h <= 0) return 0.0
        return w * h / maxOf(1e-9, minOf(a.w * a.h, b.w * b.h))
    }

    fun close() {
        recognizers.values.forEach { it.close() }
        recognizers.clear()
    }

    private suspend fun <T> Task<T>.await(): T = suspendCancellableCoroutine { cont ->
        addOnSuccessListener { cont.resume(it) }
        addOnFailureListener { cont.resumeWithException(it) }
    }
}
