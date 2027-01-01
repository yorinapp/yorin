package mihon.feature.translation.manga

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import mihon.feature.translation.TranslationService
import yorin.core.translation.TranslationBalloon
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationContentKind
import yorin.core.translation.TranslationFailure
import yorin.core.translation.TranslationFormat
import yorin.core.translation.TranslationManga
import yorin.core.translation.TranslationOcrLine
import yorin.core.translation.TranslationPage
import yorin.core.translation.TranslationReadingMode
import yorin.core.translation.TranslationSegments
import java.io.File
import java.io.InputStream
import java.security.MessageDigest

/** What a page came to: [file] is the lettered page, or null with [noText] / [failure]. */
class MangaPageResult(
    val file: File?,
    val balloons: Int = 0,
    val noText: Boolean = false,
    val failure: TranslationFailure? = null,
)

/**
 * One page, end to end: OCR (kept on disk, so Retranslate skips it), balloons and reading order, translation with the
 * neighbouring balloons as context, then covering and lettering. Results are files under the translation cache; a
 * page with a failed balloon is never shown as translated.
 */
class MangaPageTranslator(
    private val service: TranslationService,
    private val ocr: MangaOcr,
    private val dir: File,
) {
    private val json = Json { ignoreUnknownKeys = true }

    private fun sha(s: String) = MessageDigest.getInstance("SHA-256").digest(s.toByteArray())
        .joinToString("") { "%02x".format(it) }.take(32)

    /** Where the lettered page for these inputs lives, whether or not it exists yet. */
    fun renderedFile(pageKey: String, config: TranslationConfig, style: MangaStyle, minConfidence: Float) = File(
        dir,
        "page3_" + sha(
            listOf(
                pageKey, config.mode, config.source, config.target, config.provider, config.model,
                style.font, style.textCase, style.mode, style.colors, style.size, minConfidence,
            ).joinToString("|"),
        ) + ".webp",
    )

    private fun ocrFile(pageKey: String, from: String, accurate: Boolean) =
        File(dir, "ocr2_" + sha("$pageKey|${ocr.scriptFor(from)}|$accurate") + ".json")

    suspend fun translate(
        pageKey: String,
        source: () -> InputStream,
        config: TranslationConfig,
        style: MangaStyle,
        accurate: Boolean,
        minConfidence: Float,
        reuseOcr: Boolean = true,
    ): MangaPageResult = withContext(Dispatchers.Default) {
        val target = renderedFile(pageKey, config, style, minConfidence)
        if (target.isFile) return@withContext MangaPageResult(target)
        dir.mkdirs()
        val bitmap = decode(source) ?: return@withContext MangaPageResult(null, noText = true)
        try {
            val cached = ocrFile(pageKey, config.source, accurate)
            val raw = (if (reuseOcr) readOcr(cached) else null)
                ?: ocr.recognize(bitmap, config.source, accurate).also {
                    if (it.lines.isNotEmpty()) writeOcr(cached, it)
                }
            val page = MangaLettering.dropOutlineMarks(raw, bitmap)
            val regions = MangaLettering.lineRegions(page, bitmap, minConfidence.toDouble())
            val balloons = MangaLettering.blocks(
                TranslationManga.balloons(page, style.mode, minConfidence.toDouble()),
                page,
                bitmap,
                style.mode,
                minConfidence.toDouble(),
                regions,
            )
            if (balloons.isEmpty()) return@withContext MangaPageResult(null, noText = true)
            val segments = balloons.map { TranslationSegments.protect(it.text, TranslationFormat.PLAIN) }
            val result = service.engine.translate(segments.map { it.text }, config, TranslationContentKind.MANGA)
            if (!result.complete) return@withContext MangaPageResult(null, balloons.size, failure = result.failure)
            val letters: List<Pair<TranslationBalloon, String>> = balloons.mapIndexed { i, b ->
                b to TranslationSegments.restore(segments[i], result.texts[i]!!, TranslationFormat.PLAIN)
            }
            val rendered = MangaLettering.render(
                bitmap,
                letters,
                style,
                page,
                skipEffects = minConfidence > 0,
                regions = regions,
            )
            try {
                val tmp = File(dir, target.name + ".tmp")
                tmp.outputStream().use { out ->
                    val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        Bitmap.CompressFormat.WEBP_LOSSY
                    } else {
                        @Suppress("DEPRECATION")
                        Bitmap.CompressFormat.WEBP
                    }
                    rendered.compress(format, 92, out)
                }
                tmp.renameTo(target)
            } finally {
                rendered.recycle()
            }
            MangaPageResult(target, balloons.size)
        } finally {
            bitmap.recycle()
        }
    }

    /** A blurred version of the page, for "Blur until translated". */
    suspend fun blurred(pageKey: String, source: () -> InputStream): File? = withContext(Dispatchers.Default) {
        val target = File(dir, "blur_" + sha(pageKey) + ".webp")
        if (target.isFile) return@withContext target
        dir.mkdirs()
        val bitmap = decode(source) ?: return@withContext null
        val blur = MangaLettering.blurred(bitmap)
        bitmap.recycle()
        target.outputStream().use { blur.compress(Bitmap.CompressFormat.JPEG, 70, it) }
        blur.recycle()
        target
    }

    /** Decodes with a sample size so a very long page stays under about 24 million pixels. */
    private fun decode(source: () -> InputStream): Bitmap? {
        val bytes = source().use { it.readBytes() }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (bounds.outWidth.toLong() / sample * (bounds.outHeight / sample) > 24_000_000L) sample *= 2
        return BitmapFactory.decodeByteArray(
            bytes,
            0,
            bytes.size,
            BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            },
        )
    }

    private fun writeOcr(file: File, page: TranslationPage) {
        val root = buildJsonObject {
            put("w", page.width)
            put("h", page.height)
            put(
                "lines",
                buildJsonArray {
                    page.lines.forEach {
                        add(
                            buildJsonObject {
                                put("x", it.x)
                                put("y", it.y)
                                put("w", it.w)
                                put("h", it.h)
                                put("t", it.text)
                                put("c", it.confidence)
                            },
                        )
                    }
                },
            )
        }
        file.writeText(root.toString())
    }

    private fun readOcr(file: File): TranslationPage? = runCatching {
        if (!file.isFile) return null
        val root = json.parseToJsonElement(file.readText()).jsonObject
        TranslationPage(
            root.getValue("w").jsonPrimitive.double,
            root.getValue("h").jsonPrimitive.double,
            root.getValue("lines").jsonArray.map {
                val o = it.jsonObject
                TranslationOcrLine(
                    o.getValue("x").jsonPrimitive.double,
                    o.getValue("y").jsonPrimitive.double,
                    o.getValue("w").jsonPrimitive.double,
                    o.getValue("h").jsonPrimitive.double,
                    o.getValue("t").jsonPrimitive.content,
                    o.getValue("c").jsonPrimitive.double,
                )
            },
        )
    }.getOrNull()
}
