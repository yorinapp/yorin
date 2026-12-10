package mihon.feature.novels.reader

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.DropdownMenu
import mihon.app.di.appGraph
import mihon.feature.novels.NovelContents
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.ui.text
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.FormatListBulleted
import mihon.icons.materialsymbols.rounded.ArrowBack
import mihon.icons.materialsymbols.rounded.BookmarkAdd
import mihon.icons.materialsymbols.rounded.BookmarkRemove
import mihon.icons.materialsymbols.rounded.KeyboardArrowLeft
import mihon.icons.materialsymbols.rounded.KeyboardArrowRight
import mihon.icons.materialsymbols.rounded.MoreVert
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors

/** Back, book and chapter, then Contents, Search, Bookmark, Aa and More. */
@Composable
internal fun NovelTopChrome(
    model: NovelReaderModel,
    background: Color,
    text: Color,
    onBack: () -> Unit,
    onContents: () -> Unit,
    onSettings: () -> Unit,
    onFullScreen: () -> Unit,
    onBookDetails: () -> Unit,
) {
    var more by remember { mutableStateOf(false) }
    val title = listOfNotNull(model.novel?.title, model.chapter?.name).joinToString(" · ")
    val settingsDescription = stringResource(MR.strings.novels_reader_settings)
    Row(
        modifier = Modifier.fillMaxWidth().background(background).systemBarsPadding().height(56.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(onClick = onBack, modifier = Modifier.size(48.dp)) {
            Icon(MaterialSymbols.Rounded.ArrowBack, stringResource(MR.strings.action_close), tint = text)
        }
        Text(
            text = title,
            color = text,
            style = MaterialTheme.typography.titleSmall,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        IconButton(onClick = onContents, modifier = Modifier.size(44.dp)) {
            Icon(
                MaterialSymbols.AutoMirroredRounded.FormatListBulleted,
                stringResource(MR.strings.novels_rd_contents),
                tint = text,
            )
        }
        IconButton(onClick = model::openSearch, modifier = Modifier.size(44.dp)) {
            Icon(MaterialSymbols.Rounded.Search, stringResource(MR.strings.novels_rd_search), tint = text)
        }
        IconButton(onClick = model::toggleBookmark, modifier = Modifier.size(44.dp)) {
            Icon(
                if (model.bookmarked) MaterialSymbols.Rounded.BookmarkRemove else MaterialSymbols.Rounded.BookmarkAdd,
                stringResource(
                    if (model.bookmarked) MR.strings.novels_rd_bookmark_remove else MR.strings.novels_rd_bookmark_add,
                ),
                tint = if (model.bookmarked) IosColors.Novels else text,
            )
        }
        TextButton(onClick = onSettings, modifier = Modifier.height(48.dp)) {
            Text(
                "Aa",
                color = text,
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.semantics { contentDescription = settingsDescription },
            )
        }
        Box {
            IconButton(onClick = { more = true }, modifier = Modifier.size(44.dp)) {
                Icon(MaterialSymbols.Rounded.MoreVert, stringResource(MR.strings.novels_rd_more), tint = text)
            }
            DropdownMenu(expanded = more, onDismissRequest = { more = false }) {
                DropdownMenuItem(
                    text = { Text(stringResource(MR.strings.novels_rs_listen)) },
                    onClick = {
                        more = false
                        if (model.speech == NovelReaderModel.Speech.OFF) model.startSpeech() else model.stopSpeech()
                    },
                )
                DropdownMenuItem(
                    text = {
                        Text(
                            stringResource(
                                if (model.autoRunning) {
                                    MR.strings.novels_rs_auto_stop
                                } else {
                                    MR.strings.novels_rs_auto_start
                                },
                            ),
                        )
                    },
                    onClick = {
                        more = false
                        model.toggleAuto()
                    },
                )
                DropdownMenuItem(
                    text = { Text(stringResource(MR.strings.novels_rd_full_screen)) },
                    onClick = {
                        more = false
                        onFullScreen()
                    },
                )
                DropdownMenuItem(
                    text = { Text(stringResource(MR.strings.novels_rd_book_details)) },
                    onClick = {
                        more = false
                        onBookDetails()
                    },
                )
            }
        }
    }
}

/** The scrubber (the whole book, or the chapter), previous and next chapter, and the position line. */
@Composable
internal fun NovelBottomChrome(model: NovelReaderModel, background: Color, text: Color) {
    val segments = remember(model.chapters, model.bookWords) { if (model.isBook) model.segments() else emptyList() }
    val value = model.scrubValue(segments)
    val ticks = remember(segments) { NovelContents.ticks(segments) }
    val wpm = LocalContext.current.appGraph.novelPreferences.wordsPerMinute
    val left = NovelReadingMath.timeLeft(
        NovelReadingMath.minutes(model.chapterWords * (1 - model.progression), wpm),
    ).text()
    val position = if (model.finishedBook) {
        stringResource(MR.strings.novels_finished)
    } else {
        listOfNotNull(
            model.bookPages.takeIf { model.isBook && it > 0 }
                ?.let { stringResource(MR.strings.novels_rd_book_page, model.bookPage) },
            model.chapter?.name?.takeIf { model.isBook },
            "${NovelReadingMath.percent(value)}%".takeIf { !(model.isBook && model.bookPages > 0) },
            left?.let { stringResource(MR.strings.novels_in_chapter, it) },
        ).joinToString(" · ")
    }
    Column(Modifier.fillMaxWidth().background(background).systemBarsPadding().padding(bottom = 4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(
                onClick = model::openPrevious,
                enabled = model.previousChapter != null,
                modifier = Modifier.size(48.dp),
            ) {
                Icon(
                    MaterialSymbols.Rounded.KeyboardArrowLeft,
                    stringResource(MR.strings.action_previous_chapter),
                    tint = text,
                )
            }
            Scrubber(
                value = value,
                ticks = ticks,
                text = text,
                description = stringResource(
                    if (model.isBook) MR.strings.novels_rd_scrub_book else MR.strings.novels_rd_scrub_chapter,
                ),
                label = { model.scrubLabel(it, segments) },
                onChange = { v, final ->
                    // Another chapter of a book opens once, when the thumb is released.
                    val same = !model.isBook || NovelContents.fromBook(segments, v)?.first?.id == model.chapter?.id
                    if (same || final) model.scrubTo(v, segments)
                },
                modifier = Modifier.weight(1f),
            )
            IconButton(
                onClick = model::openNext,
                enabled = model.nextChapter != null,
                modifier = Modifier.size(48.dp),
            ) {
                Icon(
                    MaterialSymbols.Rounded.KeyboardArrowRight,
                    stringResource(MR.strings.action_next_chapter),
                    tint = text,
                )
            }
        }
        Text(
            text = position,
            color = text.copy(alpha = 0.8f),
            style = MaterialTheme.typography.labelMedium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
        )
    }
}

/** A track with chapter ticks, an accent thumb and a label above it while dragged. */
@Composable
internal fun Scrubber(
    value: Double,
    ticks: List<Double>,
    text: Color,
    description: String,
    label: (Double) -> String,
    onChange: (Double, Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    var dragging by remember { mutableStateOf(false) }
    var dragValue by remember { mutableFloatStateOf(0f) }
    var width by remember { mutableFloatStateOf(1f) }
    val shown = if (dragging) dragValue.toDouble() else value
    val padPx = with(androidx.compose.ui.platform.LocalDensity.current) { THUMB_PAD.toPx() }
    fun at(x: Float) = ((x - padPx) / (width - 2 * padPx).coerceAtLeast(1f)).coerceIn(0f, 1f)
    Box(
        modifier = modifier
            .height(44.dp)
            .semantics {
                contentDescription = description
                progressBarRangeInfo = ProgressBarRangeInfo(shown.toFloat(), 0f..1f)
                setProgress { target ->
                    onChange(target.toDouble(), true)
                    true
                }
            }
            .pointerInput(Unit) {
                detectTapGestures { offset -> onChange(at(offset.x).toDouble(), true) }
            }
            .pointerInput(Unit) {
                detectDragGestures(
                    onDragStart = { offset ->
                        dragging = true
                        dragValue = at(offset.x)
                    },
                    onDragEnd = {
                        dragging = false
                        onChange(dragValue.toDouble(), true)
                    },
                    onDragCancel = { dragging = false },
                ) { change, _ ->
                    change.consume()
                    dragValue = at(change.position.x)
                    onChange(dragValue.toDouble(), false)
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        Canvas(Modifier.fillMaxWidth().height(44.dp)) {
            width = size.width
            val pad = THUMB_PAD.toPx()
            val span = size.width - 2 * pad
            val y = size.height / 2
            drawLine(text.copy(alpha = 0.22f), Offset(pad, y), Offset(pad + span, y), strokeWidth = 4.dp.toPx())
            drawLine(
                IosColors.Novels,
                Offset(pad, y),
                Offset(pad + span * shown.toFloat().coerceIn(0f, 1f), y),
                strokeWidth = 4.dp.toPx(),
            )
            ticks.forEach { tick ->
                val x = pad + span * tick.toFloat()
                drawLine(
                    text.copy(alpha = 0.45f),
                    Offset(x, y - 5.dp.toPx()),
                    Offset(x, y + 5.dp.toPx()),
                    1.5.dp.toPx(),
                )
            }
            drawCircle(IosColors.Novels, 8.dp.toPx(), Offset(pad + span * shown.toFloat().coerceIn(0f, 1f), y))
        }
        if (dragging) {
            Text(
                text = label(shown),
                color = Color.Black,
                style = MaterialTheme.typography.labelSmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .offset(y = (-34).dp)
                    .background(IosColors.Novels, RoundedCornerShape(6.dp))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
            )
        }
    }
}

private val THUMB_PAD = 10.dp
