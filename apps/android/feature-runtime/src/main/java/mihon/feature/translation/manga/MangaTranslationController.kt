package mihon.feature.translation.manga

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.ui.reader.model.ReaderPage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationFailure
import java.io.File
import java.io.InputStream
import java.util.Collections
import java.util.WeakHashMap

data class MangaTranslationState(
    val enabled: Boolean = false,
    val showOriginal: Boolean = false,
    val blur: Boolean = false,
    val running: Boolean = false,
    /** The page (1-based) being translated right now, for the "Translating page N" pill; null between pages. */
    val workingPage: Int? = null,
    /** The last page (1-based) of the unbroken run of translated pages from the page being read. */
    val upToPage: Int = 0,
    val failure: TranslationFailure.Kind? = null,
    val failureMessage: String? = null,
    val noText: Int = 0,
)

/**
 * Pictures translation in the reader: for the page being read and a few ahead, the page's image is replaced by the
 * lettered one ([ReaderPage.stream] answers it), and the viewer is told to read the page again. Original / Translated
 * only switches which stream the page gives. Only the pages near the reader are worked on, one at a time, and their
 * results sit in files, so memory holds one decoded page.
 */
class MangaTranslationController(
    private val scope: CoroutineScope,
    private val translator: MangaPageTranslator,
    private val ahead: () -> Int,
    private val accurate: () -> Boolean,
    private val minConfidence: () -> Float,
) {
    var state by mutableStateOf(MangaTranslationState())
        private set

    private class Wrapped(val original: () -> InputStream, var rendered: File? = null, var pending: Boolean = false)

    private val wrapped = Collections.synchronizedMap(WeakHashMap<ReaderPage, Wrapped>())
    private var config: TranslationConfig? = null
    private var style = MangaStyle()
    private var job: Job? = null
    private var current: ReaderPage? = null
    private val noText = mutableSetOf<ReaderPage>()

    fun key(page: ReaderPage) = "${page.chapter.chapter.id}:${page.index}"

    fun enable(config: TranslationConfig, style: MangaStyle, blur: Boolean, page: ReaderPage?) {
        this.config = config
        this.style = style
        state = state.copy(enabled = true, showOriginal = false, blur = blur, failure = null, failureMessage = null)
        page?.let(::onPage)
    }

    fun disable() {
        job?.cancel()
        state = MangaTranslationState()
        val all = synchronized(wrapped) { wrapped.keys.toList() }
        all.forEach { page ->
            wrapped[page]?.let {
                page.stream = it.original
                refresh(page)
            }
        }
        wrapped.clear()
    }

    /** The reader is on [page]: work on it and the next few. */
    fun onPage(page: ReaderPage) {
        current = page
        if (!state.enabled) return
        job?.cancel()
        job = scope.launch { work(page, force = false, reuseOcr = true) }
    }

    /** Retry after a failure, from the page being read. */
    fun retry() {
        current?.let { onPage(it) }
    }

    fun showOriginal(show: Boolean) {
        state = state.copy(showOriginal = show)
        val all = synchronized(wrapped) { wrapped.keys.toList() }
        all.forEach(::refresh)
    }

    fun retranslatePage(page: ReaderPage) {
        val c = config ?: return
        job?.cancel()
        job = scope.launch {
            wrapped[page]?.rendered?.delete()
            wrapped[page]?.rendered = null
            noText -= page
            state = state.copy(running = true, failure = null, failureMessage = null)
            run(page, c, reuseOcr = true)
            state = state.copy(running = false)
        }
    }

    fun retranslateChapter(page: ReaderPage) {
        job?.cancel()
        val pages = page.chapter.pages ?: return
        pages.forEach { p ->
            wrapped[p]?.rendered?.delete()
            wrapped[p]?.rendered = null
        }
        noText.clear()
        job = scope.launch { work(page, force = true, reuseOcr = true) }
    }

    /** Every page of the chapter from [page] to its end. */
    fun translateChapter(page: ReaderPage) {
        job?.cancel()
        job = scope.launch { work(page, force = false, reuseOcr = true, whole = true) }
    }

    private suspend fun work(start: ReaderPage, force: Boolean, reuseOcr: Boolean, whole: Boolean = false) {
        val c = config ?: return
        val pages = start.chapter.pages ?: return
        state = state.copy(running = true, failure = null, failureMessage = null)
        val last = if (whole) pages.lastIndex else minOf(pages.lastIndex, start.index + ahead())
        for (i in start.index..last) {
            val page = pages[i]
            if (wrapped[page]?.rendered != null || page in noText) continue
            if (!run(page, c, reuseOcr)) {
                state = state.copy(running = false)
                return
            }
        }
        state = state.copy(running = false)
    }

    /** One page; false when the run should stop (a failure the banner now shows). */
    private suspend fun run(page: ReaderPage, c: TranslationConfig, reuseOcr: Boolean): Boolean {
        val entry = ensureWrapped(page) ?: return true
        entry.pending = true
        state = state.copy(workingPage = page.index + 1)
        if (state.blur) refresh(page)
        val result = try {
            translator.translate(
                pageKey = key(page),
                source = entry.original,
                config = c,
                style = style,
                accurate = accurate(),
                minConfidence = minConfidence(),
                reuseOcr = reuseOcr,
            )
        } finally {
            entry.pending = false
            state = state.copy(workingPage = null)
        }
        when {
            result.file != null -> {
                entry.rendered = result.file
                refresh(page)
                updateProgress()
            }
            result.noText -> {
                noText += page
                state = state.copy(noText = noText.size)
                if (state.blur) refresh(page)
            }
            else -> {
                val f = result.failure
                state = state.copy(failure = f?.kind ?: TranslationFailure.Kind.NETWORK, failureMessage = f?.message)
                if (state.blur) refresh(page)
                return false
            }
        }
        return true
    }

    private fun updateProgress() {
        val start = current ?: return
        val pages = start.chapter.pages ?: return
        var i = start.index
        while (i < pages.size && (wrapped[pages[i]]?.rendered != null || pages[i] in noText)) i++
        state = state.copy(upToPage = i)
    }

    /** Waits for the page's own image, then makes [ReaderPage.stream] answer the right one. */
    private suspend fun ensureWrapped(page: ReaderPage): Wrapped? {
        wrapped[page]?.let { return it }
        if (page.stream == null) {
            withContext(Dispatchers.IO) { page.chapter.pageLoader?.loadPage(page) }
            withTimeoutOrNull(LOAD_TIMEOUT_MS) {
                page.statusFlow.first { it == Page.State.Ready || it is Page.State.Error }
            }
        }
        val original = page.stream ?: return null
        val entry = Wrapped(original)
        wrapped[page] = entry
        page.stream = {
            val rendered = entry.rendered
            when {
                state.showOriginal || !state.enabled -> entry.original()
                rendered != null && rendered.isFile -> rendered.inputStream()
                entry.pending && state.blur -> blurredStream(page, entry) ?: entry.original()
                else -> entry.original()
            }
        }
        return entry
    }

    private fun blurredStream(page: ReaderPage, entry: Wrapped): InputStream? =
        runBlocking { translator.blurred(key(page), entry.original) }?.inputStream()

    /** Tells the viewer holding the page to read its image again. */
    private fun refresh(page: ReaderPage) {
        scope.launch {
            if (page.status != Page.State.Ready) return@launch
            page.status = Page.State.LoadPage
            delay(REFRESH_GAP_MS)
            page.status = Page.State.Ready
        }
    }

    private companion object {
        const val LOAD_TIMEOUT_MS = 30_000L
        const val REFRESH_GAP_MS = 80L
    }
}
