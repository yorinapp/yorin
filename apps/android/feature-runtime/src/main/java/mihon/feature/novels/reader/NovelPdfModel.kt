package mihon.feature.novels.reader

import android.graphics.Bitmap
import android.graphics.Point
import android.graphics.RectF
import android.util.LruCache
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mihon.feature.novels.NovelPdf
import mihon.feature.novels.PdfBook
import mihon.feature.novels.PdfBookPrefs
import mihon.feature.novels.PdfFit
import mihon.feature.novels.PdfLayoutMode
import mihon.feature.novels.PdfOutline
import mihon.feature.novels.PdfOutlineEntry
import mihon.feature.novels.PdfSelection
import mihon.feature.novels.PdfView
import mihon.feature.novels.PdfViewPrefs
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelProgress
import mihon.app.di.FeatureRuntimeGraph as AppGraph

/**
 * The PDF reader's state: one chapter row per PDF, the position a page index saved like desktop's `PdfView` does (the
 * locator `{"chapter": <chapter id>, "page": n}`, progress `(n + 1) / total`). Saves 800 ms after the last page turn.
 */
class NovelPdfModel(
    private val graph: AppGraph,
    private val novelId: Long,
    private val startChapterId: Long,
    private val scope: CoroutineScope,
) {
    var novel by mutableStateOf<Novel?>(null)
        private set
    var book by mutableStateOf<PdfBook?>(null)
        private set
    var loading by mutableStateOf(true)
        private set
    var failure by mutableStateOf<String?>(null)
        private set
    var page by mutableIntStateOf(0)
        private set
    var chromeVisible by mutableStateOf(false)

    /** How every PDF is shown, and this book's fit and zoom. */
    var view by mutableStateOf(graph.novelPreferences.pdfView.get().let(PdfView::parseView))
        private set
    var bookPrefs by mutableStateOf(graph.novelPreferences.pdfBook(novelId).get().let(PdfView::parseBook))
        private set

    /** Written by the screen: two pages are shown side by side now. */
    var spreadActive by mutableStateOf(false)

    /** Every page's size in points once read (the scroll layout needs them to place pages); null until then. */
    var pageSizes by mutableStateOf<List<Pair<Float, Float>>?>(null)
        private set

    enum class Sheet { NONE, VIEW, PAGES, SEARCH }

    var sheet by mutableStateOf(Sheet.NONE)

    var searchQuery by mutableStateOf("")
        private set
    var searching by mutableStateOf(false)
        private set

    /** The matches of the search by page index, as rectangles in points. */
    var matches by mutableStateOf<Map<Int, List<RectF>>>(emptyMap())
        private set

    /** The PDF's bookmarks, read after the book opens; empty when it has none. */
    var outline by mutableStateOf<List<PdfOutlineEntry>>(emptyList())
        private set

    /** The text the reader has picked, drawn over its page. */
    var selection by mutableStateOf<PdfSelection?>(null)
        private set

    /** Small renders of pages for the Pages sheet. */
    val thumbnails = LruCache<Int, Bitmap>(THUMBNAIL_CACHE)

    /** The reader's volume-key setting for this book. */
    private val volumeKeys = graph.novelPreferences.readerSettings(novelId).volumeKeys
    private var zoomJob: Job? = null
    private var searchJob: Job? = null
    private var selectJob: Job? = null
    private val incognito = graph.basePreferences.incognitoMode.get()
    private var chapter: NovelChapter? = null
    private var saveJob: Job? = null
    private var dirty = false
    private var reachedEnd = false
    private var shownAt = 0L
    private var activeMs = 0L

    val total: Int get() = book?.pageCount ?: 0

    fun start(missing: String, damaged: String, protected: String) {
        scope.launch {
            val loaded = graph.novelRepository.getById(novelId)
            novel = loaded
            val chapters = graph.novelChapterRepository.getByNovelId(novelId).sortedBy { it.sourceOrder }
            chapter = chapters.firstOrNull { it.id == startChapterId } ?: chapters.firstOrNull()
            val file = loaded?.let { graph.novelFiles.bookFile(it) }
            if (file == null || chapter == null) {
                failure = missing
            } else {
                try {
                    val opened = withContext(Dispatchers.IO) { PdfBook.open(file) }
                    book = opened
                    page = NovelPdf.pageFromLocator(chapter?.locator, opened.pageCount)
                    shownAt = System.currentTimeMillis()
                    if (opened.pageCount == 0) failure = damaged else loadSizes(opened)
                    outline = withContext(Dispatchers.IO) { PdfOutline.read(file) }
                } catch (_: SecurityException) {
                    failure = protected
                } catch (_: Exception) {
                    failure = damaged
                }
            }
            loading = false
        }
    }

    private fun loadSizes(opened: PdfBook) {
        scope.launch {
            pageSizes = runCatching { List(opened.pageCount) { opened.size(it) } }.getOrNull()
        }
    }

    fun updateView(change: (PdfViewPrefs) -> PdfViewPrefs) {
        view = change(view)
        graph.novelPreferences.pdfView.set(PdfView.encodeView(view))
    }

    fun setFit(fit: PdfFit) = saveBook(PdfBookPrefs(fit, 1f))

    /** Pinch and double tap keep the zoom for this book (written 500 ms after the last change). */
    fun setZoom(zoom: Float) {
        bookPrefs = bookPrefs.copy(zoom = PdfView.clampZoom(zoom))
        zoomJob?.cancel()
        zoomJob = scope.launch {
            delay(ZOOM_SAVE_MS)
            saveBook(bookPrefs)
        }
    }

    private fun saveBook(prefs: PdfBookPrefs) {
        bookPrefs = prefs
        graph.novelPreferences.pdfBook(novelId).set(PdfView.encodeBook(prefs))
    }

    /** A page turn: a spread in the paged layout, a page in the scroll one. Returns false at the book's ends. */
    fun turn(forward: Boolean) {
        if (total <= 0) return
        val next = if (view.layout == PdfLayoutMode.PAGED) {
            PdfView.spreadStep(page, total, spreadActive, view.coverAlone, forward)
        } else {
            NovelPdf.clampPage(page + if (forward) 1 else -1, total)
        }
        goTo(next)
    }

    /** True when a volume key should turn the page (the setting is on and no bar is open). */
    fun handlesVolumeKeys(): Boolean = volumeKeys && !chromeVisible && sheet == Sheet.NONE

    /** Picks text on [page] between two points in page points; clears the pick when nothing is there. */
    fun select(page: Int, from: Point, to: Point) {
        val opened = book ?: return
        selectJob?.cancel()
        selectJob = scope.launch { selection = opened.select(page, from, to) }
    }

    fun clearSelection() {
        selection = null
    }

    fun searchSelection() {
        val text = selection?.text ?: return
        selection = null
        sheet = Sheet.SEARCH
        search(text.take(MAX_SEARCH_CHARS))
    }

    fun search(query: String) {
        searchQuery = query
        searchJob?.cancel()
        val opened = book
        if (opened == null || query.trim().length < PdfView.MIN_SEARCH) {
            matches = emptyMap()
            searching = false
            return
        }
        searchJob = scope.launch {
            searching = true
            val found = sortedMapOf<Int, List<RectF>>()
            var count = 0
            for (index in 0 until opened.pageCount) {
                ensureActive()
                val hits = opened.search(index, query.trim())
                if (hits.isNotEmpty()) {
                    found[index] = hits
                    count += hits.size
                    matches = found.toMap()
                }
                if (count >= MAX_HITS) break
            }
            matches = found.toMap()
            searching = false
        }
    }

    fun goTo(target: Int) {
        val next = NovelPdf.clampPage(target, total)
        if (next == page && dirty) return
        if (next != page) selection = null
        page = next
        dirty = true
        if (next >= total - 1) reachedEnd = true
        saveJob?.cancel()
        saveJob = scope.launch {
            delay(SAVE_DELAY_MS)
            flush()
        }
    }

    /** Writes the page now (the reader closes, or the debounce ran out). */
    fun flush() {
        val chapter = chapter ?: return
        if (!dirty || total == 0) return
        dirty = false
        val now = System.currentTimeMillis()
        // A pause longer than 45 s was not reading.
        if (shownAt != 0L && now - shownAt < PAUSE_MS) activeMs += now - shownAt
        shownAt = now
        val elapsed = activeMs
        activeMs = 0
        if (incognito) return
        val markRead = reachedEnd
        val write =
            NovelProgress(
                NovelPdf.locator(chapter.id.toString(), page),
                NovelPdf.progress(page, total),
                markRead,
                elapsed,
            )
        scope.launch {
            runCatching { graph.novelChapterRepository.saveProgress(chapter.id, write) }
            if (markRead) runCatching { graph.novelTrackingManager.chapterRead(novelId, chapter) }
        }
    }

    fun close() {
        flush()
        saveBook(bookPrefs)
        book?.close()
        book = null
    }

    private companion object {
        const val SAVE_DELAY_MS = 800L
        const val PAUSE_MS = 45_000L
        const val ZOOM_SAVE_MS = 500L
        const val MAX_HITS = 500
        const val MAX_SEARCH_CHARS = 80
        const val THUMBNAIL_CACHE = 60
    }
}
