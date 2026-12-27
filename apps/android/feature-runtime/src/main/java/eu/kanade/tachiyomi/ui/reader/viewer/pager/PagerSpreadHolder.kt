package eu.kanade.tachiyomi.ui.reader.viewer.pager

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Paint
import android.graphics.Point
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.widget.FrameLayout
import android.widget.LinearLayout
import androidx.core.graphics.applyCanvas
import androidx.core.graphics.createBitmap
import androidx.core.view.isVisible
import com.davemorrissey.labs.subscaleview.decoder.Decoder
import com.davemorrissey.labs.subscaleview.provider.OpenStreamProvider
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.ui.reader.capture.sampleSizeFor
import eu.kanade.tachiyomi.ui.reader.model.ReaderPage
import eu.kanade.tachiyomi.ui.reader.viewer.ReaderPageErrorView
import eu.kanade.tachiyomi.ui.reader.viewer.ReaderPageImageView
import eu.kanade.tachiyomi.ui.reader.viewer.ReaderProgressIndicator
import eu.kanade.tachiyomi.widget.ViewPagerAdapter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import logcat.LogPriority
import okio.Buffer
import okio.BufferedSource
import tachiyomi.core.common.util.system.ImageUtil
import tachiyomi.core.common.util.system.logcat
import kotlin.math.min

/**
 * View of the ViewPager that shows the two pages of a [spread] side by side as one image, so they zoom and pan
 * together. Until both are ready each page shows its progress or error on its own half.
 */
@SuppressLint("ViewConstructor")
class PagerSpreadHolder(
    readerThemedContext: Context,
    val viewer: PagerViewer,
    val spread: PagerSpread,
) : ReaderPageImageView(readerThemedContext), ViewPagerAdapter.PositionableView {

    /**
     * Item that identifies this view. Needed by the adapter to not recreate views.
     */
    override val item: Any
        get() = spread

    private val leftToRight = spread.leftToRight(viewer.isReversed)

    private val halves = leftToRight.map { PageHalf(it) }

    private val halvesLayout = LinearLayout(readerThemedContext).apply {
        halves.forEach { addView(it, LinearLayout.LayoutParams(0, LayoutParams.MATCH_PARENT, 1f)) }
    }

    /**
     * The left page's width in the drawn spread, to tell which page a long tap is on.
     */
    private var leftWidth = 0

    private val scope = MainScope()

    private var loadJob: Job? = null

    init {
        pageColorFilter = viewer.pageColorFilter
        addView(halvesLayout, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
        loadPages()
        loadJob = scope.launch { processStatus() }
    }

    override fun onDetachedFromWindow() {
        super.onDetachedFromWindow()
        loadJob?.cancel()
        loadJob = null
        // The pager never attaches a holder again, and a spread's image is too large to wait for the collector
        recycle()
    }

    /**
     * Asks the loader for both pages, the first one last: it downloads around the page asked for last, which then
     * takes in its partner.
     */
    fun loadPages() {
        val loader = spread.first.chapter.pageLoader ?: return
        scope.launch(Dispatchers.IO) {
            loader.loadPage(spread.second)
            loader.loadPage(spread.first)
        }
    }

    fun pageAt(x: Float): ReaderPage {
        val imageX = imageX(x) ?: return leftToRight[if (x < width / 2) 0 else 1]
        return leftToRight[if (imageX < leftWidth) 0 else 1]
    }

    private suspend fun processStatus() = coroutineScope {
        halves.forEach { half -> launch { half.page.statusFlow.collectLatest(half::setState) } }
        combine(spread.first.statusFlow, spread.second.statusFlow) { first, second ->
            first == Page.State.Ready && second == Page.State.Ready
        }
            .distinctUntilChanged()
            .collectLatest { ready -> if (ready) setImage() }
    }

    /**
     * Called when both pages are ready.
     */
    private suspend fun setImage() {
        halves.forEach { it.showDecoding() }
        val streams = leftToRight.map { it.stream ?: return }
        var reading = leftToRight.first()
        try {
            val image = spreadDraws.withPermit {
                val buffers = withContext(Dispatchers.IO) {
                    leftToRight.zip(streams) { page, stream ->
                        reading = page
                        stream().use { Buffer().readFrom(it) }
                    }
                }
                withContext(Dispatchers.Default) { drawSpread(buffers) { reading = it } }
            }
            when (image) {
                is SpreadImage.Alone -> viewer.onPagesAlone(image.pages)
                is SpreadImage.Drawn -> {
                    leftWidth = image.leftWidth
                    setImage(
                        BitmapDrawable(resources, image.bitmap),
                        Config(
                            zoomDuration = viewer.general.doubleTapAnimDuration,
                            minimumScaleType = viewer.paged.page.imageScaleType.value,
                            // Each page was cropped on its own before they were drawn together
                            cropBorders = false,
                            zoomStartPosition = viewer.imageZoomType,
                            landscapeZoom = viewer.paged.page.landscapeZoom,
                        ),
                    )
                    pageBackground = image.background
                }
            }
        } catch (e: Throwable) {
            if (e is CancellationException) throw e
            logcat(LogPriority.ERROR, e)
            halves[leftToRight.indexOf(reading)].showError(e)
        }
    }

    /**
     * Draws the pages side by side at one height, the tallest page's but at most twice the screen's, or returns the
     * pages that can't share a spread: wide ones, a spread already, and animated ones, which would stop. [onReading]
     * is told of each page as it's read, to tell which one failed.
     */
    private fun drawSpread(buffers: List<BufferedSource>, onReading: (ReaderPage) -> Unit): SpreadImage {
        val decoders = mutableListOf<Decoder>()
        try {
            val sizes = leftToRight.zip(buffers) { page, buffer ->
                onReading(page)
                if (ImageUtil.isAnimatedAndSupported(buffer)) return@zip null
                Decoder(viewer.paged.page.cropBorders).also(decoders::add)
                    .init(context, OpenStreamProvider(buffer.peek().inputStream()))
            }
            val alone = leftToRight.filterIndexed { index, _ -> sizes[index].let { it == null || it.x > it.y } }
            if (alone.isNotEmpty()) return SpreadImage.Alone(alone)

            val pageSizes = sizes.requireNoNulls()
            var height = min(pageSizes.maxOf { it.y }, 2 * resources.displayMetrics.heightPixels)
            val fullWidth = pageSizes.sumOf { it.widthAt(height) }
            if (fullWidth > MAX_SPREAD_WIDTH) height = (height.toLong() * MAX_SPREAD_WIDTH / fullWidth).toInt()
            val widths = pageSizes.map { it.widthAt(height) }

            val bitmap = createBitmap(widths.sum(), height)
            try {
                val paint = Paint(Paint.FILTER_BITMAP_FLAG)
                var left = 0f
                bitmap.applyCanvas {
                    leftToRight.forEachIndexed { index, page ->
                        onReading(page)
                        val size = pageSizes[index]
                        val decoded = decoders[index].decodeRegion(
                            Rect(0, 0, size.x, size.y),
                            sampleSizeFor(size.y, height),
                        )
                        drawBitmap(decoded, null, RectF(left, 0f, left + widths[index], height.toFloat()), paint)
                        decoded.recycle()
                        left += widths[index]
                    }
                }
                val background = if (viewer.general.automaticBackground) {
                    ImageUtil.chooseBackground(context, buffers[leftToRight.indexOf(spread.first)].peek().inputStream())
                } else {
                    null
                }
                return SpreadImage.Drawn(bitmap, widths.first(), background)
            } catch (e: Throwable) {
                bitmap.recycle()
                throw e
            }
        } finally {
            decoders.forEach { it.recycle() }
        }
    }

    override fun onImageLoaded() {
        super.onImageLoaded()
        halvesLayout.isVisible = false
    }

    override fun onImageLoadError(error: Throwable?) {
        super.onImageLoadError(error)
        halves.forEach { it.showError(error) }
    }

    override fun onScaleChanged(newScale: Float) {
        super.onScaleChanged(newScale)
        viewer.activity.hideMenu()
    }

    /**
     * A page's half of the holder, where it shows its progress or error until the spread is drawn.
     */
    private inner class PageHalf(val page: ReaderPage) : FrameLayout(this@PagerSpreadHolder.context) {

        private val progressIndicator = ReaderProgressIndicator(context).also { addView(it) }

        private var errorLayout: ReaderPageErrorView? = null

        suspend fun setState(state: Page.State) {
            when (state) {
                Page.State.Queue, Page.State.LoadPage -> showProgress()
                Page.State.DownloadImage -> {
                    showProgress()
                    page.progressFlow.collectLatest { progressIndicator.setProgress(it) }
                }
                // Without a spinner while it waits for its partner, which may have failed
                Page.State.Ready -> {
                    progressIndicator.hide()
                    removeErrorLayout()
                }
                is Page.State.Error -> showError(state.error)
            }
        }

        fun showDecoding() {
            progressIndicator.setProgress(0)
            showProgress()
        }

        fun showError(error: Throwable?) {
            progressIndicator.hide()
            val errorLayout = errorLayout ?: ReaderPageErrorView(context).also {
                addView(it, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT))
                errorLayout = it
            }
            errorLayout.bind(
                page = page,
                error = error,
                sourceId = viewer.activity.viewModel.manga?.source,
                onButtonPressChange = { pressed -> viewer.pager.setGestureDetectorEnabled(!pressed) },
            )
            halvesLayout.isVisible = true
            halvesLayout.bringToFront()
        }

        private fun showProgress() {
            progressIndicator.show()
            removeErrorLayout()
        }

        private fun removeErrorLayout() {
            errorLayout?.let(::removeView)
            errorLayout = null
        }
    }

    private sealed interface SpreadImage {
        class Alone(val pages: List<ReaderPage>) : SpreadImage
        class Drawn(val bitmap: Bitmap, val leftWidth: Int, val background: Drawable?) : SpreadImage
    }
}

private fun Point.widthAt(height: Int): Int = (x.toLong() * height / y).toInt()

/**
 * Two pages and the spread drawn from them are in memory at once, so the holders around the current one draw theirs
 * one at a time.
 */
private val spreadDraws = Semaphore(1)

// The widest bitmap every GPU can upload as one texture
private const val MAX_SPREAD_WIDTH = 4096
