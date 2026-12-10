package mihon.feature.novels

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Point
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.graphics.pdf.models.selection.SelectionBoundary
import android.os.Build
import android.os.ParcelFileDescriptor
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt

/** Text picked on a page: [bounds] in points. */
class PdfSelection(val page: Int, val text: String, val bounds: List<RectF>)

/** An open PDF (`android.graphics.pdf.PdfRenderer`: one page open at a time, so calls take turns). No reflow. */
class PdfBook private constructor(
    private val descriptor: ParcelFileDescriptor,
    private val renderer: PdfRenderer,
) : Closeable {
    private val lock = Mutex()
    val pageCount: Int = renderer.pageCount

    private val sizes = ConcurrentHashMap<Int, Pair<Float, Float>>()
    private val crops = ConcurrentHashMap<Int, PdfRect>()

    /** The page drawn [widthPx] wide on white; only [part] of it (its fractions) when given. */
    suspend fun render(index: Int, widthPx: Int, part: PdfRect = PdfRect.FULL): Bitmap = withContext(Dispatchers.IO) {
        lock.withLock {
            renderer.openPage(NovelPdf.clampPage(index, pageCount)).use { page ->
                val w = page.width.coerceAtLeast(1)
                val h = page.height.coerceAtLeast(1)
                val partW = (part.x1 - part.x0).coerceAtLeast(0.01f)
                val partH = (part.y1 - part.y0).coerceAtLeast(0.01f)
                val scale = widthPx.toFloat() / (w * partW)
                val height = (h * partH * scale).roundToInt().coerceAtLeast(1)
                Bitmap.createBitmap(widthPx, height, Bitmap.Config.ARGB_8888).also { bitmap ->
                    bitmap.eraseColor(Color.WHITE)
                    val matrix = Matrix().apply {
                        postScale(scale, scale)
                        postTranslate(-part.x0 * w * scale, -part.y0 * h * scale)
                    }
                    page.render(bitmap, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                }
            }
        }
    }

    /** The page's size in points (width, height). */
    suspend fun size(index: Int): Pair<Float, Float> {
        val i = NovelPdf.clampPage(index, pageCount)
        sizes[i]?.let { return it }
        return withContext(Dispatchers.IO) {
            lock.withLock {
                renderer.openPage(i).use { Pair(it.width.toFloat(), it.height.toFloat()) }
            }
        }.also { sizes[i] = it }
    }

    /** The part of the page that holds ink, found on a small render and kept for the session. */
    suspend fun crop(index: Int): PdfRect {
        val i = NovelPdf.clampPage(index, pageCount)
        crops[i]?.let { return it }
        val small = render(i, CROP_WIDTH)
        val pixels = IntArray(small.width * small.height)
        small.getPixels(pixels, 0, small.width, 0, 0, small.width, small.height)
        val rect = PdfView.cropRect(pixels, small.width, small.height)
        small.recycle()
        crops[i] = rect
        return rect
    }

    /** Whether this Android can search the text of a page (the platform renderer gained it in Android 15). */
    val canSearch: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM

    /** The places of [query] on a page, as rectangles in points; empty when there are none or search is missing. */
    suspend fun search(index: Int, query: String): List<RectF> {
        if (!canSearch) return emptyList()
        return withContext(Dispatchers.IO) {
            lock.withLock {
                runCatching {
                    renderer.openPage(NovelPdf.clampPage(index, pageCount)).use { page ->
                        page.searchText(query).flatMap { it.bounds }.filter { !it.isEmpty }
                    }
                }.getOrDefault(emptyList())
            }
        }
    }

    /** The text between two points of a page (in points) and where it lies; one point selects the word under it. */
    suspend fun select(index: Int, from: Point, to: Point): PdfSelection? {
        if (!canSearch) return null
        return withContext(Dispatchers.IO) {
            lock.withLock {
                runCatching {
                    renderer.openPage(NovelPdf.clampPage(index, pageCount)).use { page ->
                        val picked = page.selectContent(SelectionBoundary(from), SelectionBoundary(to))
                            ?: return@use null
                        val contents = picked.selectedTextContents
                        val text = contents.joinToString(" ") { it.text }.trim()
                        if (text.isEmpty()) {
                            null
                        } else {
                            PdfSelection(index, text, contents.flatMap { it.bounds }.filter { !it.isEmpty })
                        }
                    }
                }.getOrNull()
            }
        }
    }

    /** The page's width over its height. */
    suspend fun aspect(index: Int): Float = withContext(Dispatchers.IO) {
        lock.withLock {
            renderer.openPage(NovelPdf.clampPage(index, pageCount)).use {
                it.width.toFloat() /
                    it.height.coerceAtLeast(1)
            }
        }
    }

    override fun close() {
        runCatching { renderer.close() }
        runCatching { descriptor.close() }
    }

    companion object {
        private const val CROP_WIDTH = 160

        /** Throws `IOException` for a damaged file and `SecurityException` for a password-protected one. */
        fun open(file: File): PdfBook {
            val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            return try {
                PdfBook(descriptor, PdfRenderer(descriptor))
            } catch (e: Exception) {
                descriptor.close()
                throw e
            }
        }

        /** The first page as a JPEG for a cover; null when it cannot be drawn. */
        suspend fun firstPage(file: File, widthPx: Int = 480): ByteArray? = runCatching {
            open(file).use { book ->
                if (book.pageCount == 0) return null
                val bitmap = book.render(0, widthPx)
                ByteArrayOutputStream().use { out ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
                    bitmap.recycle()
                    out.toByteArray()
                }
            }
        }.getOrNull()
    }
}
