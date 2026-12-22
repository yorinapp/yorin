package mihon.feature.novels.reader

import android.content.ClipData
import android.graphics.Bitmap
import android.graphics.Point
import android.graphics.RectF
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import mihon.feature.novels.NovelReaderTheme
import mihon.feature.novels.PdfBook
import mihon.feature.novels.PdfLayoutMode
import mihon.feature.novels.PdfRect
import mihon.feature.novels.PdfView
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.FormatListBulleted
import mihon.icons.materialsymbols.rounded.ArrowBack
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.theme.LocalDeviceCapabilities
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

@Composable
fun NovelPdfReaderScreen(model: NovelPdfModel, locked: Boolean, onBack: () -> Unit) {
    val book = model.book
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        when {
            model.loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            model.failure != null || book == null -> Box(Modifier.fillMaxSize().systemBarsPadding()) {
                EmptyScreen(message = model.failure.orEmpty(), icon = MaterialSymbols.Rounded.Error)
                IconButton(onClick = onBack, modifier = Modifier.then(tvInitialFocus()).size(48.dp)) {
                    Icon(MaterialSymbols.Rounded.ArrowBack, stringResource(MR.strings.action_close))
                }
            }
            else -> PdfReader(model, book, locked, onBack)
        }
    }
}

@Composable
private fun PdfReader(model: NovelPdfModel, book: PdfBook, locked: Boolean, onBack: () -> Unit) {
    val view = model.view
    val colours = NovelReaderTheme.of(view.theme.id)
    val desk = Color(colours.background)
    val ink = Color(colours.text)
    val look = remember(view.theme, view.brightness) {
        PdfView.lookMatrix(view.theme, view.brightness)?.let { ColorFilter.colorMatrix(ColorMatrix(it)) }
    }
    val tv = LocalDeviceCapabilities.current.isDpad
    // A tap on the page hides the bars; the remote has only Back for that.
    BackHandler(enabled = tv && model.chromeVisible) { model.chromeVisible = false }
    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .background(desk)
            .onKeyEvent { event ->
                if (event.key != Key.Menu) return@onKeyEvent false
                if (event.type == KeyEventType.KeyUp && !event.nativeKeyEvent.isCanceled) {
                    model.chromeVisible = !model.chromeVisible
                }
                true
            },
    ) {
        val spread = view.layout == PdfLayoutMode.PAGED &&
            PdfView.useSpread(view.spread, maxWidth.value, maxHeight.value, book.pageCount)
        SideEffect { model.spreadActive = spread }
        if (view.layout == PdfLayoutMode.PAGED) {
            PdfPaged(model, book, spread, look, locked)
        } else {
            PdfScroll(model, book, look, locked)
        }
        val shown = if (view.layout == PdfLayoutMode.PAGED) {
            PdfView.spreadPages(model.page, book.pageCount, spread, view.coverAlone)
        } else {
            listOf(model.page)
        }
        val status = statusText(shown, book.pageCount)
        AnimatedVisibility(
            visible = model.chromeVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.TopCenter),
        ) { PdfTopBar(model, book, desk, ink, onBack) }
        AnimatedVisibility(
            visible = model.chromeVisible,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter),
        ) { PdfBottomBar(model, book, desk, ink, status) }
        if (!model.chromeVisible) {
            Text(
                text = status,
                color = ink.copy(alpha = 0.55f),
                style = MaterialTheme.typography.labelSmall,
                textAlign = TextAlign.Center,
                modifier = Modifier.align(
                    Alignment.BottomCenter,
                ).fillMaxWidth().systemBarsPadding().padding(bottom = 2.dp),
            )
        }
        model.selection?.let { PdfSelectionBar(model, it.text, Modifier.align(Alignment.TopCenter)) }
        PdfSheets(model, book)
    }
}

/** Copy and Search for the picked text. */
@Composable
private fun PdfSelectionBar(model: NovelPdfModel, text: String, modifier: Modifier) {
    val clipboard = LocalClipboard.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    Row(
        modifier.systemBarsPadding().padding(top = 8.dp).clip(RoundedCornerShape(24.dp))
            .background(MaterialTheme.colorScheme.surfaceContainerHigh),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        TextButton(onClick = {
            scope.launch { clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(null, text))) }
            model.clearSelection()
        }) { Text(stringResource(MR.strings.copy)) }
        TextButton(onClick = model::searchSelection) { Text(stringResource(MR.strings.action_search)) }
    }
}

@Composable
private fun statusText(pages: List<Int>, total: Int): String {
    val s = PdfView.status(pages, total) ?: return ""
    return if (s.first == s.last) {
        stringResource(MR.strings.novels_pdf_status_one, s.first, s.total, s.percent)
    } else {
        stringResource(MR.strings.novels_pdf_status_two, s.first, s.last, s.total, s.percent)
    }
}

/** Back, the title, then Pages, Search (when this Android can) and View. */
@Composable
private fun PdfTopBar(model: NovelPdfModel, book: PdfBook, background: Color, text: Color, onBack: () -> Unit) {
    val viewDescription = stringResource(MR.strings.novels_pdf_view)
    Row(
        Modifier.fillMaxWidth().background(background).systemBarsPadding().height(56.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(onClick = onBack, modifier = Modifier.size(48.dp)) {
            Icon(MaterialSymbols.Rounded.ArrowBack, stringResource(MR.strings.action_close), tint = text)
        }
        Text(
            text = model.novel?.title.orEmpty(),
            color = text,
            style = MaterialTheme.typography.titleSmall,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        IconButton(
            onClick = { model.sheet = NovelPdfModel.Sheet.PAGES },
            modifier = Modifier.then(tvInitialFocus()).size(44.dp),
        ) {
            Icon(
                MaterialSymbols.AutoMirroredRounded.FormatListBulleted,
                stringResource(MR.strings.novels_pdf_thumbnails),
                tint = text,
            )
        }
        if (book.canSearch) {
            IconButton(onClick = { model.sheet = NovelPdfModel.Sheet.SEARCH }, modifier = Modifier.size(44.dp)) {
                Icon(MaterialSymbols.Rounded.Search, stringResource(MR.strings.novels_rd_search), tint = text)
            }
        }
        TextButton(onClick = { model.sheet = NovelPdfModel.Sheet.VIEW }, modifier = Modifier.height(48.dp)) {
            Text(
                "Aa",
                color = text,
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.semantics { contentDescription = viewDescription },
            )
        }
    }
}

/** The scrubber over the whole book and the status line. */
@Composable
private fun PdfBottomBar(model: NovelPdfModel, book: PdfBook, background: Color, text: Color, status: String) {
    val last = max(1, book.pageCount - 1)
    Column(Modifier.fillMaxWidth().background(background).systemBarsPadding().padding(bottom = 4.dp)) {
        Scrubber(
            value = model.page.toDouble() / last,
            ticks = emptyList(),
            text = text,
            description = stringResource(MR.strings.novels_pdf_page_slider),
            label = { "${(it * last).roundToInt() + 1} / ${book.pageCount}" },
            onChange = { v, _ -> model.goTo((v * last).roundToInt()) },
            modifier = Modifier.padding(horizontal = 12.dp),
            keyStep = 1f / last,
        )
        Text(
            text = status,
            color = text.copy(alpha = 0.8f),
            style = MaterialTheme.typography.labelMedium,
            maxLines = 1,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
        )
    }
}

// -- Paged ------------------------------------------------------------------------------------------------------

@Composable
private fun PdfPaged(model: NovelPdfModel, book: PdfBook, spread: Boolean, look: ColorFilter?, locked: Boolean) {
    val cover = model.view.coverAlone
    val starts = remember(book.pageCount, spread, cover) { PdfView.spreadStarts(book.pageCount, spread, cover) }
    fun spreadIndex(page: Int) = starts.indexOf(PdfView.spreadPages(page, book.pageCount, spread, cover).first())
    // A change of how pages group starts a fresh pager at the page being read.
    key(starts.size, spread, cover) {
        val pager = rememberPagerState(initialPage = spreadIndex(model.page).coerceAtLeast(0)) { starts.size }
        LaunchedEffect(pager) {
            snapshotFlow { pager.settledPage }.collect {
                if (starts.getOrNull(it) != PdfView.spreadPages(model.page, book.pageCount, spread, cover).first()) {
                    starts.getOrNull(it)?.let(model::goTo)
                }
            }
        }
        LaunchedEffect(model.page) {
            val target = spreadIndex(model.page)
            if (target >= 0 && pager.currentPage != target &&
                !pager.isScrollInProgress
            ) {
                pager.animateScrollToPage(target)
            }
        }
        // The page on screen scrolls first when taller than the screen: the remote cannot drag it.
        val pan = remember { mutableStateOf<(forward: Boolean) -> Boolean>({ false }) }
        HorizontalPager(
            state = pager,
            userScrollEnabled = model.bookPrefs.zoom <= ZOOMED,
            beyondViewportPageCount = 1,
            key = { starts[it] },
            modifier = Modifier.fillMaxSize().pdfRemote(model, locked) { forward ->
                if (!pan.value(forward)) model.turn(forward)
            },
        ) { index ->
            PdfSpreadLeaf(
                model = model,
                book = book,
                pages = PdfView.spreadPages(starts[index], book.pageCount, spread, cover),
                active = index == pager.currentPage,
                look = look,
                pan = pan,
            )
        }
    }
}

private class LeafPage(val index: Int, val w: Float, val h: Float, val rect: PdfRect) {
    val visibleW get() = w * (rect.x1 - rect.x0)
    val visibleH get() = h * (rect.y1 - rect.y0)
}

/**
 * One page or a pair, fitted to the viewport (whole page or width), pinch to zoom (to 5x, kept for the book), double tap
 * toggles 2.5x, a drag pans when zoomed or the content is taller than the screen. A tap at either edge turns the page.
 */
@Composable
private fun PdfSpreadLeaf(
    model: NovelPdfModel,
    book: PdfBook,
    pages: List<Int>,
    active: Boolean,
    look: ColorFilter?,
    pan: MutableState<(forward: Boolean) -> Boolean>,
) {
    val crop = model.view.crop
    val leaf by produceState<List<LeafPage>?>(null, book, pages, crop) {
        value = runCatching {
            val sizes = pages.map { book.size(it) }
            val rects = pages.map { if (crop) book.crop(it) else PdfRect.FULL }
                .let { if (crop) PdfView.levelRects(it) else it }
            pages.indices.map { LeafPage(pages[it], sizes[it].first, sizes[it].second, rects[it]) }
        }.getOrNull()
    }
    BoxWithConstraints(Modifier.fillMaxSize().clipToBounds()) {
        val density = LocalDensity.current
        val viewW = with(density) { maxWidth.toPx() }
        val viewH = with(density) { maxHeight.toPx() }
        val items = leaf
        if (items == null) {
            CircularProgressIndicator(Modifier.align(Alignment.Center))
            return@BoxWithConstraints
        }
        val fit = model.bookPrefs.fit
        val zoom = model.bookPrefs.zoom
        val scale = PdfView.fitScale(
            fit,
            items.sumOf {
                it.visibleW.toDouble()
            }.toFloat(),
            items.maxOf { it.visibleH },
            viewW,
            viewH,
        )
        val contentW = items.sumOf { (it.visibleW * scale).toDouble() }.toFloat()
        val contentH = items.maxOf { it.visibleH * scale }
        // The bitmap carries extra pixels so a zoom stays sharp; it is redrawn only when the zoom passes a step.
        val sharp = when {
            zoom <= 1.5f -> 1.5f
            zoom <= 3f -> 3f
            else -> 5f
        }
        fun limit(s: Float) = Offset(max(0f, (contentW * s - viewW) / 2), max(0f, (contentH * s - viewH) / 2))
        var offset by remember(pages, fit) { mutableStateOf(Offset(0f, limit(zoom).y)) }
        fun clamp(o: Offset, s: Float): Offset {
            val l = limit(s)
            return Offset(o.x.coerceIn(-l.x, l.x), o.y.coerceIn(-l.y, l.y))
        }
        LaunchedEffect(active) { if (!active) offset = Offset(0f, limit(zoom).y) }
        fun zoomTo(next: Float) {
            model.setZoom(next)
            offset = clamp(offset, PdfView.clampZoom(next))
        }
        if (active) {
            DisposableEffect(pan, contentW, contentH, viewW, viewH) {
                pan.value = { forward ->
                    val step = if (forward) -viewH * REMOTE_SCROLL else viewH * REMOTE_SCROLL
                    val next = clamp(offset + Offset(0f, step), model.bookPrefs.zoom)
                    (next != offset).also { if (it) offset = next }
                }
                onDispose { pan.value = { false } }
            }
        }
        Box(
            Modifier
                .fillMaxSize()
                .pointerInput(contentW, contentH, viewW, viewH) {
                    detectTapGestures(
                        onTap = { at ->
                            val x = at.x / size.width
                            when {
                                model.selection != null -> model.clearSelection()
                                model.chromeVisible -> model.chromeVisible = false
                                x < EDGE -> model.turn(forward = false)
                                x > 1 - EDGE -> model.turn(forward = true)
                                else -> model.chromeVisible = true
                            }
                        },
                        onDoubleTap = { zoomTo(if (model.bookPrefs.zoom > ZOOMED) 1f else DOUBLE_TAP_ZOOM) },
                    )
                }
                .pointerInput(contentW, contentH, viewW, viewH) {
                    awaitEachGesture {
                        awaitFirstDown(requireUnconsumed = false)
                        do {
                            val event = awaitPointerEvent(PointerEventPass.Main)
                            val pinch = event.calculateZoom()
                            val pan = event.calculatePan()
                            val s = model.bookPrefs.zoom
                            val pinching = event.changes.size >= 2
                            // A single finger is the pager's, except to pan a zoomed page or scroll a tall one.
                            val tall = contentH * s > viewH + 1f
                            val mine = pinching || s > ZOOMED || (tall && abs(pan.y) > abs(pan.x))
                            if (mine) {
                                val next = (s * pinch).coerceIn(1f, PdfView.MAX_ZOOM)
                                if (next != s) model.setZoom(next)
                                offset = clamp(offset + pan, next)
                                event.changes.forEach { if (it.positionChanged()) it.consume() }
                            }
                        } while (event.changes.any { it.pressed })
                    }
                }
                .graphicsLayer {
                    scaleX = zoom
                    scaleY = zoom
                    translationX = offset.x
                    translationY = offset.y
                },
            contentAlignment = Alignment.Center,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                items.forEach { p ->
                    PdfPageImage(
                        book = book,
                        index = p.index,
                        part = p.rect,
                        pagePoints = p.w to p.h,
                        widthPx = p.visibleW * scale,
                        renderPx = p.visibleW * scale * sharp,
                        look = look,
                        highlights = model.matches[p.index].orEmpty(),
                        picked = model.selection?.takeIf { it.page == p.index }?.bounds.orEmpty(),
                        onSelect = if (book.canSearch) { a, b -> model.select(p.index, a, b) } else null,
                    )
                }
            }
        }
    }
}

/** One page (or the [part] of it) at [widthPx] on screen, with the look and the search matches over it. */
@Composable
private fun PdfPageImage(
    book: PdfBook,
    index: Int,
    part: PdfRect,
    pagePoints: Pair<Float, Float>,
    widthPx: Float,
    renderPx: Float,
    look: ColorFilter?,
    highlights: List<RectF>,
    picked: List<RectF>,
    onSelect: ((Point, Point) -> Unit)?,
) {
    val density = LocalDensity.current
    val partW = (part.x1 - part.x0).coerceAtLeast(0.01f)
    val partH = (part.y1 - part.y0).coerceAtLeast(0.01f)
    val heightPx = widthPx * (pagePoints.second * partH) / (pagePoints.first * partW)
    val renderWidth = renderPx.roundToInt().coerceIn(1, MAX_RENDER_WIDTH)
    val bitmap by produceState<Bitmap?>(null, book, index, part, renderWidth) {
        value = runCatching { book.render(index, renderWidth, part) }.getOrNull()
    }
    val accent = NovelAccent
    Box(
        Modifier
            .size(with(density) { widthPx.toDp() }, with(density) { heightPx.toDp() })
            .then(
                if (onSelect == null) {
                    Modifier
                } else {
                    Modifier.pointerInput(part, pagePoints, widthPx) {
                        val unit = size.width / (pagePoints.first * partW)
                        fun at(o: Offset) = Point(
                            (o.x / unit + part.x0 * pagePoints.first).roundToInt(),
                            (o.y / unit + part.y0 * pagePoints.second).roundToInt(),
                        )
                        var from = Point()
                        detectDragGesturesAfterLongPress(
                            onDragStart = { o ->
                                from = at(o)
                                onSelect(from, from)
                            },
                            onDrag = { change, _ ->
                                change.consume()
                                onSelect(from, at(change.position))
                            },
                        )
                    }
                },
            )
            .drawWithContent {
                drawContent()
                val unit = size.width / (pagePoints.first * partW)
                (highlights.map { it to 0.4f } + picked.map { it to 0.3f }).forEach { (r, alpha) ->
                    drawRect(
                        color = accent.copy(alpha = alpha),
                        topLeft = Offset(
                            (r.left - part.x0 * pagePoints.first) * unit,
                            (r.top - part.y0 * pagePoints.second) * unit,
                        ),
                        size = Size(r.width() * unit, r.height() * unit),
                    )
                }
            },
    ) {
        bitmap?.let {
            Image(
                bitmap = it.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.FillBounds,
                filterQuality = FilterQuality.Medium,
                colorFilter = look,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

// -- Scroll -----------------------------------------------------------------------------------------------------

/** Every page at the full width, one under the other. */
@Composable
private fun PdfScroll(model: NovelPdfModel, book: PdfBook, look: ColorFilter?, locked: Boolean) {
    val sizes = model.pageSizes
    if (sizes == null) {
        Box(Modifier.fillMaxSize()) { CircularProgressIndicator(Modifier.align(Alignment.Center)) }
        return
    }
    val list = rememberLazyListState(initialFirstVisibleItemIndex = model.page)
    val current by remember { derivedStateOf { list.firstVisibleItemIndex } }
    LaunchedEffect(list) { snapshotFlow { current }.collect { model.goTo(it) } }
    LaunchedEffect(model.page) {
        if (list.firstVisibleItemIndex != model.page && !list.isScrollInProgress) list.scrollToItem(model.page)
    }
    val scope = rememberCoroutineScope()
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val width = with(LocalDensity.current) { maxWidth.toPx() }
        LazyColumn(
            state = list,
            modifier = Modifier.fillMaxSize().pdfRemote(model, locked) { forward ->
                val step = list.layoutInfo.viewportSize.height * REMOTE_SCROLL
                scope.launch { list.animateScrollBy(if (forward) step else -step) }
            }.pointerInput(Unit) {
                detectTapGestures {
                    if (model.selection != null) model.clearSelection() else model.chromeVisible = !model.chromeVisible
                }
            },
        ) {
            items(book.pageCount, key = { it }) { index ->
                val (w, h) = sizes[index]
                PdfPageImage(
                    book = book,
                    index = index,
                    part = PdfRect.FULL,
                    pagePoints = w to h,
                    widthPx = width,
                    renderPx = width * 1.5f,
                    look = look,
                    highlights = model.matches[index].orEmpty(),
                    picked = model.selection?.takeIf { it.page == index }?.bounds.orEmpty(),
                    onSelect = if (book.canSearch) { a, b -> model.select(index, a, b) } else null,
                )
            }
        }
    }
}

/**
 * On TV the page holds D-pad focus while nothing covers it: OK shows the bars, Left and Right turn the page, Up and
 * Down do [vertical].
 */
@Composable
private fun Modifier.pdfRemote(model: NovelPdfModel, locked: Boolean, vertical: (forward: Boolean) -> Unit): Modifier {
    if (LocalDeviceCapabilities.current.supportsTouchGestures) return this
    val requester = remember { FocusRequester() }
    LaunchedEffect(model.chromeVisible, model.sheet, locked) {
        if (!locked && !model.chromeVisible && model.sheet == NovelPdfModel.Sheet.NONE) requester.requestFocus()
    }
    return this
        .focusRequester(requester)
        .onKeyEvent { event ->
            if (locked) return@onKeyEvent false
            val down = event.type == KeyEventType.KeyDown
            if (!down && event.nativeKeyEvent.isCanceled) return@onKeyEvent true
            when (event.key) {
                // On release: the bars' first button takes focus at once and must not get this key's release.
                Key.DirectionCenter, Key.Enter, Key.NumPadEnter, Key.ButtonA -> if (!down) model.chromeVisible = true
                Key.DirectionLeft, Key.PageUp, Key.ChannelDown -> if (down) model.turn(forward = false)
                Key.DirectionRight, Key.PageDown, Key.ChannelUp -> if (down) model.turn(forward = true)
                Key.DirectionUp -> if (down) vertical(false)
                Key.DirectionDown -> if (down) vertical(true)
                else -> return@onKeyEvent false
            }
            true
        }
        // Off the D-pad's path while the bars show, or Down from the top bar would land on the page.
        .focusProperties { canFocus = !locked && !model.chromeVisible }
        .focusable()
}

private const val MAX_RENDER_WIDTH = 3000
private const val REMOTE_SCROLL = 0.9f
private const val DOUBLE_TAP_ZOOM = 2.5f
private const val ZOOMED = 1.05f
private const val EDGE = 0.2f
