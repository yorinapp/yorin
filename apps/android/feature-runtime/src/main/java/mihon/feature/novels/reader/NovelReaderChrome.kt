package mihon.feature.novels.reader

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.GlassTheme
import eu.kanade.presentation.components.glassPanel
import eu.kanade.presentation.reader.appbars.ReaderTopBar
import mihon.app.di.appGraph
import mihon.feature.novels.NovelChapterOpening
import mihon.feature.novels.NovelContents
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.ui.text
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.FormatListBulleted
import mihon.icons.materialsymbols.rounded.Bedtime
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.ScreenRotation
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.SkipNext
import mihon.icons.materialsymbols.rounded.SkipPrevious
import mihon.icons.materialsymbols.rounded.Translate
import mihon.icons.materialsymbols.rounded.ViewAgenda
import mihon.icons.materialsymbols.rounded.VolumeUp
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.theme.LocalDeviceCapabilities
import kotlin.math.roundToInt

private val slide = tween<IntOffset>(200)
private val fade = tween<Float>(150)

/** What the reader's bars ask of the screen. */
internal class NovelBarActions(
    val onBack: () -> Unit,
    val onContents: () -> Unit,
    val onSearch: () -> Unit,
    val onQuick: (Int) -> Unit,
    val onSettings: () -> Unit,
    val onFullScreen: () -> Unit,
    val onBookDetails: () -> Unit,
    val onOpenInWebView: (() -> Unit)?,
    val onToggleRotation: () -> Unit,
    val onTranslate: () -> Unit,
)

/** The bars sit on text, so unlike the manga reader's glass they are solid: the page must not read through. */
private val ReaderGlass = Color(0xFF1C1C1E)

/**
 * The manga reader's chrome for a book: a glass top bar, previous and next chapter on a background around the
 * progress slider, and the icon bar; read aloud takes the bottom in place of the slider, as in the boards.
 */
@Composable
internal fun NovelReaderBars(
    visible: Boolean,
    model: NovelReaderModel,
    rotationLocked: Boolean,
    actions: NovelBarActions,
) {
    val panel = Modifier.glassPanel(background = ReaderGlass)
    val readingAloud = model.speech != NovelReaderModel.Speech.OFF
    val scrolling = model.readingMode != NovelReaderModel.ReadingMode.PAGED
    var autoBar by remember { mutableStateOf(false) }
    GlassTheme {
        Column(Modifier.fillMaxHeight()) {
            AnimatedVisibility(
                visible = visible,
                enter = slideInVertically(slide) { -it } + fadeIn(fade),
                exit = slideOutVertically(slide) { -it } + fadeOut(fade),
            ) {
                NovelTopBar(model, panel.statusBarsPadding().padding(horizontal = 10.dp, vertical = 6.dp), actions)
            }
            Column(Modifier.weight(1f)) {}
            AnimatedVisibility(
                visible = visible,
                enter = slideInVertically(slide) { it } + fadeIn(fade),
                exit = slideOutVertically(slide) { it } + fadeOut(fade),
            ) {
                Column(
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.navigationBarsPadding().padding(bottom = 8.dp),
                ) {
                    if (readingAloud) {
                        NovelReadAloudPanel(model)
                    } else {
                        if (scrolling && (autoBar || model.autoRunning)) {
                            NovelAutoScrollBar(model, onClose = {
                                autoBar = false
                                if (model.autoRunning) model.toggleAuto()
                            })
                        }
                        NovelChapterNavigator(model)
                        NovelIconBar(
                            model = model,
                            rotationLocked = rotationLocked,
                            actions = actions,
                            onAuto = {
                                autoBar = true
                                model.toggleAuto()
                            },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun NovelTopBar(model: NovelReaderModel, modifier: Modifier, actions: NovelBarActions) {
    val opening = model.chapter?.let { NovelChapterOpening.of(it.name, it.number.takeIf { n -> n >= 0 }, model.isBook) }
    val wpm = LocalContext.current.appGraph.novelPreferences.wordsPerMinute
    val left = NovelReadingMath.timeLeft(
        NovelReadingMath.minutes(model.chapterWords * (1 - model.progression), wpm),
    ).text()
    val subtitle = listOfNotNull(
        opening?.kicker?.takeIf { it.isNotEmpty() }?.replace("Chapter ", "Ch. "),
        opening?.title?.takeIf { it.isNotEmpty() },
        left,
    ).joinToString(" · ")
    ReaderTopBar(
        modifier = modifier,
        mangaTitle = model.novel?.title,
        chapterTitle = subtitle,
        navigateUp = actions.onBack,
        bookmarked = model.bookmarked,
        onToggleBookmarked = model::toggleBookmark,
        onOpenInWebView = actions.onOpenInWebView,
        onOpenInBrowser = null,
        onShare = null,
        extraActions = listOf(
            AppBar.OverflowAction(stringResource(MR.strings.novels_rd_contents), onClick = actions.onContents),
            AppBar.OverflowAction(stringResource(MR.strings.novels_rd_search), onClick = actions.onSearch),
            AppBar.OverflowAction(stringResource(MR.strings.novels_rd_book_details), onClick = actions.onBookDetails),
            AppBar.OverflowAction(stringResource(MR.strings.novels_rd_full_screen), onClick = actions.onFullScreen),
        ),
    )
}

/** Previous chapter, the position slider and next chapter, each on a glass background (the manga reader's navigator). */
@Composable
private fun NovelChapterNavigator(model: NovelReaderModel) {
    val segments = remember(model.chapters, model.bookWords) { if (model.isBook) model.segments() else emptyList() }
    val value = model.scrubValue(segments)
    val ticks = remember(segments) { NovelContents.ticks(segments) }
    val pages = model.pages
    val showPages = !model.continuousOn && !model.isBook && pages > 1
    val leftLabel = when {
        model.isBook && model.bookPages > 0 -> model.bookPage.toString()
        showPages -> (model.page + 1).toString()
        else -> NovelReadingMath.percent(value).toString()
    }
    val rightLabel = when {
        model.isBook && model.bookPages > 0 -> model.bookPages.toString()
        showPages -> pages.toString()
        else -> "100"
    }
    val button = IconButtonDefaults.filledIconButtonColors(
        containerColor = ReaderGlass,
        disabledContainerColor = ReaderGlass,
        contentColor = Color.White,
        disabledContentColor = Color.White.copy(alpha = 0.35f),
    )
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        FilledIconButton(
            onClick = model::openPrevious,
            enabled = model.previousChapter != null,
            colors = button,
        ) {
            Icon(MaterialSymbols.Rounded.SkipPrevious, stringResource(MR.strings.action_previous_chapter))
        }
        Row(
            modifier = Modifier
                .weight(1f)
                .padding(horizontal = 6.dp)
                .clip(RoundedCornerShape(24.dp))
                .background(ReaderGlass)
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(contentAlignment = Alignment.CenterEnd) {
                Text(leftLabel, fontWeight = FontWeight.Bold)
                // The widest label, so the slider does not shift while the number grows.
                Text(rightLabel, color = Color.Transparent, fontWeight = FontWeight.Bold)
            }
            Scrubber(
                value = value,
                ticks = ticks,
                text = Color.White,
                description = stringResource(
                    if (model.isBook) MR.strings.novels_rd_scrub_book else MR.strings.novels_rd_scrub_chapter,
                ),
                label = { model.scrubLabel(it, segments) },
                onChange = { v, final ->
                    // Another chapter of a book opens once, when the thumb is released.
                    val same = !model.isBook || NovelContents.fromBook(segments, v)?.first?.id == model.chapter?.id
                    if (same || final) model.scrubTo(v, segments)
                },
                modifier = Modifier.weight(1f).padding(horizontal = 8.dp),
            )
            Text(rightLabel, fontWeight = FontWeight.Bold)
        }
        FilledIconButton(
            onClick = model::openNext,
            enabled = model.nextChapter != null,
            colors = button,
        ) {
            Icon(MaterialSymbols.Rounded.SkipNext, stringResource(MR.strings.action_next_chapter))
        }
    }
}

/** Contents, mode, Aa, read aloud, auto-scroll, rotation lock and settings, as the manga reader's icon bar. */
@Composable
private fun NovelIconBar(
    model: NovelReaderModel,
    rotationLocked: Boolean,
    actions: NovelBarActions,
    onAuto: () -> Unit,
) {
    Row(
        modifier = Modifier
            .padding(horizontal = 10.dp)
            .fillMaxWidth()
            .glassPanel(background = ReaderGlass)
            .padding(horizontal = 4.dp, vertical = 4.dp)
            .pointerInput(Unit) {},
        horizontalArrangement = Arrangement.SpaceEvenly,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(onClick = actions.onContents, modifier = Modifier.then(tvInitialFocus(!model.finishedBook))) {
            Icon(MaterialSymbols.AutoMirroredRounded.FormatListBulleted, stringResource(MR.strings.novels_rd_contents))
        }
        IconButton(onClick = { actions.onQuick(0) }) {
            Icon(MaterialSymbols.Rounded.ViewAgenda, stringResource(MR.strings.novels_qs_mode))
        }
        IconButton(onClick = { actions.onQuick(1) }) {
            Text(
                "Aa",
                fontFamily = FontFamily.Serif,
                fontSize = 19.sp,
                fontWeight = FontWeight.Medium,
                modifier = Modifier.semantics { contentDescription = "Aa" },
            )
        }
        IconButton(onClick = model::startSpeech) {
            Icon(MaterialSymbols.Rounded.VolumeUp, stringResource(MR.strings.novels_rs_listen))
        }
        IconButton(onClick = onAuto) {
            Icon(
                if (model.autoRunning) MaterialSymbols.RoundedFilled.Pause else MaterialSymbols.RoundedFilled.PlayArrow,
                stringResource(
                    if (model.autoRunning) MR.strings.novels_rs_auto_stop else MR.strings.novels_rs_auto_start,
                ),
            )
        }
        IconButton(onClick = actions.onTranslate) {
            Icon(
                MaterialSymbols.Rounded.Translate,
                stringResource(MR.strings.translation_book_translate),
                tint = if (model.translation.state.active) NovelAccent else Color.White,
            )
        }
        IconButton(onClick = actions.onToggleRotation) {
            Icon(
                MaterialSymbols.Rounded.ScreenRotation,
                stringResource(MR.strings.rotation_type),
                tint = if (rotationLocked) NovelAccent else Color.White,
            )
        }
        IconButton(onClick = actions.onSettings) {
            Icon(MaterialSymbols.Rounded.Settings, stringResource(MR.strings.action_settings))
        }
    }
}

/** Play or pause and the speed of auto-scroll in Scroll and Continuous; it pauses while a finger is down. */
@Composable
private fun NovelAutoScrollBar(model: NovelReaderModel, onClose: () -> Unit) {
    Row(
        modifier = Modifier
            .padding(horizontal = 10.dp)
            .fillMaxWidth()
            .glassPanel(background = ReaderGlass)
            .padding(horizontal = 8.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        IconButton(onClick = model::toggleAuto) {
            Icon(
                if (model.autoRunning) MaterialSymbols.RoundedFilled.Pause else MaterialSymbols.RoundedFilled.PlayArrow,
                stringResource(
                    if (model.autoRunning) MR.strings.novels_rs_auto_stop else MR.strings.novels_rs_auto_start,
                ),
                tint = NovelAccent,
            )
        }
        Text(
            stringResource(MR.strings.novels_auto_scroll),
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier.weight(1f),
        )
        RoundButton("−", stringResource(MR.strings.novels_auto_slower), enabled = model.settings.autoScroll > 1) {
            model.autoFaster(false)
        }
        Text(
            "${model.settings.autoScroll.coerceAtLeast(1)}×",
            fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center,
            modifier = Modifier.widthIn(min = 44.dp),
        )
        RoundButton("+", stringResource(MR.strings.novels_auto_faster), enabled = model.settings.autoScroll < 10) {
            model.autoFaster(true)
        }
        IconButton(onClick = onClose) {
            Icon(MaterialSymbols.Rounded.Close, stringResource(MR.strings.action_close))
        }
    }
}

@Composable
internal fun RoundButton(label: String, description: String, enabled: Boolean = true, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(40.dp)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = if (enabled) 0.1f else 0.05f))
            .semantics { contentDescription = description }
            .pointerInput(enabled) { if (enabled) detectTapGestures { onClick() } },
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            color = Color.White.copy(alpha = if (enabled) 1f else 0.35f),
            fontSize = 20.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

private val READ_ALOUD_SPEEDS = listOf(0.8, 1.0, 1.2, 1.5, 2.0)
private val SLEEP_STEPS = listOf(0, 15, 30, 60)

/** The read-aloud panel: voice and time left, progress, speed, previous, play or pause, next and the sleep timer. */
@Composable
internal fun NovelReadAloudPanel(model: NovelReaderModel) {
    val playing = model.speech == NovelReaderModel.Speech.PLAYING
    val voice = model.voices.firstOrNull { it.first == model.settings.ttsVoice }?.second
        ?.substringAfterLast(" · ")
        ?: model.settings.ttsVoice.takeIf { it.isNotEmpty() }
        ?: stringResource(MR.strings.novels_rs_tts_voice_default)
    val left = model.speechMinutesLeft()
    val rate = model.settings.ttsRate
    val total = model.speechSentences
    val speedLabel = stringResource(MR.strings.novels_ra_speed)
    val sleepLabel = if (model.sleepMinutes > 0) {
        stringResource(MR.strings.novels_minutes_short, model.sleepMinutes)
    } else {
        stringResource(MR.strings.novels_ra_sleep)
    }
    val fraction = if (total > 1) model.speechAt.toDouble() / (total - 1) else 0.0
    Column(
        modifier = Modifier
            .padding(horizontal = 10.dp)
            .fillMaxWidth()
            .glassPanel(shape = RoundedCornerShape(28.dp), background = Color(0xFF28282E))
            .padding(horizontal = 16.dp, vertical = 14.dp)
            .pointerInput(Unit) {},
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                stringResource(MR.strings.novels_ra_title, voice),
                color = Color.White.copy(alpha = 0.75f),
                style = MaterialTheme.typography.bodySmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            if (left > 0) {
                Text(
                    stringResource(MR.strings.novels_ra_left, left),
                    color = Color.White.copy(alpha = 0.75f),
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            IconButton(onClick = model::stopSpeech, modifier = Modifier.size(32.dp)) {
                Icon(
                    MaterialSymbols.Rounded.Close,
                    stringResource(MR.strings.novels_rs_listen_stop),
                    modifier = Modifier.size(18.dp),
                )
            }
        }
        Scrubber(
            value = fraction,
            ticks = emptyList(),
            text = Color.White,
            description = stringResource(MR.strings.novels_rd_scrub_chapter),
            label = { "${(it * 100).roundToInt()}%" },
            onChange = { v, final -> if (final) model.seekSpeech(v) },
            modifier = Modifier.fillMaxWidth(),
        )
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            Box(
                modifier = Modifier
                    .height(40.dp)
                    .clip(RoundedCornerShape(20.dp))
                    .background(Color.White.copy(alpha = 0.1f))
                    .semantics { contentDescription = speedLabel }
                    .pointerInput(rate) {
                        detectTapGestures {
                            val next = READ_ALOUD_SPEEDS.firstOrNull { it > rate + 0.01 } ?: READ_ALOUD_SPEEDS.first()
                            model.setSpeechRate(next)
                        }
                    }
                    .padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) { Text("${"%.1f".format(rate).removeSuffix(".0")}×", fontWeight = FontWeight.Medium) }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(onClick = model::previousSentence, modifier = Modifier.size(48.dp)) {
                    Icon(MaterialSymbols.Rounded.SkipPrevious, stringResource(MR.strings.novels_ra_previous))
                }
                FilledIconButton(
                    onClick = { if (playing) model.pauseSpeech() else model.resumeSpeech() },
                    modifier = Modifier.size(64.dp),
                    shape = RoundedCornerShape(20.dp),
                    colors = IconButtonDefaults.filledIconButtonColors(
                        containerColor = NovelAccent,
                        contentColor = OnNovelAccent,
                    ),
                ) {
                    Icon(
                        if (playing) MaterialSymbols.RoundedFilled.Pause else MaterialSymbols.RoundedFilled.PlayArrow,
                        stringResource(
                            if (playing) MR.strings.novels_rs_listen_pause else MR.strings.novels_rs_listen_play,
                        ),
                        modifier = Modifier.size(28.dp),
                    )
                }
                IconButton(onClick = model::nextSentence, modifier = Modifier.size(48.dp)) {
                    Icon(MaterialSymbols.Rounded.SkipNext, stringResource(MR.strings.novels_ra_next))
                }
            }
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .clip(CircleShape)
                    .background(
                        if (model.sleepMinutes >
                            0
                        ) {
                            NovelAccent.copy(alpha = 0.35f)
                        } else {
                            Color.White.copy(alpha = 0.1f)
                        },
                    )
                    .semantics { contentDescription = sleepLabel }
                    .pointerInput(model.sleepMinutes) {
                        detectTapGestures {
                            val at = SLEEP_STEPS.indexOf(model.sleepMinutes).coerceAtLeast(0)
                            model.setSleepTimer(SLEEP_STEPS[(at + 1) % SLEEP_STEPS.size])
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                Icon(MaterialSymbols.Rounded.Bedtime, contentDescription = null, modifier = Modifier.size(18.dp))
            }
        }
    }
}

/**
 * A track with chapter ticks, an accent thumb and a label above it while dragged. On TV Left and Right move it by
 * [keyStep], as a drag that ends when the key is released, and hand focus on at either end.
 */
@Composable
internal fun Scrubber(
    value: Double,
    ticks: List<Double>,
    text: Color,
    description: String,
    label: (Double) -> String,
    onChange: (Double, Boolean) -> Unit,
    modifier: Modifier = Modifier,
    keyStep: Float = 0.01f,
) {
    val accent = NovelAccent
    var dragging by remember { mutableStateOf(false) }
    var dragValue by remember { mutableFloatStateOf(0f) }
    var width by remember { mutableFloatStateOf(1f) }
    val shown = if (dragging) dragValue.toDouble() else value
    val padPx = with(androidx.compose.ui.platform.LocalDensity.current) { THUMB_PAD.toPx() }
    fun at(x: Float) = ((x - padPx) / (width - 2 * padPx).coerceAtLeast(1f)).coerceIn(0f, 1f)
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier = modifier
            .height(44.dp)
            .then(
                if (LocalDeviceCapabilities.current.isDpad) {
                    Modifier
                        .onKeyEvent { event ->
                            val delta = when (event.key) {
                                Key.DirectionLeft -> -keyStep
                                Key.DirectionRight -> keyStep
                                else -> return@onKeyEvent false
                            }
                            when (event.type) {
                                KeyEventType.KeyDown -> {
                                    val from = if (dragging) dragValue else value.toFloat()
                                    val next = (from + delta).coerceIn(0f, 1f)
                                    if (!dragging && next == from) return@onKeyEvent false
                                    dragging = true
                                    dragValue = next
                                    onChange(next.toDouble(), false)
                                }
                                KeyEventType.KeyUp -> {
                                    if (!dragging) return@onKeyEvent false
                                    dragging = false
                                    onChange(dragValue.toDouble(), true)
                                }
                                else -> return@onKeyEvent false
                            }
                            true
                        }
                        .focusable(interactionSource = interaction)
                        .indication(interaction, LocalIndication.current)
                } else {
                    Modifier
                },
            )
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
            val track = 8.dp.toPx()
            val x = pad + span * shown.toFloat().coerceIn(0f, 1f)
            drawLine(text.copy(alpha = 0.12f), Offset(pad, y), Offset(pad + span, y), track, StrokeCap.Round)
            drawLine(accent, Offset(pad, y), Offset(x, y), track, StrokeCap.Round)
            ticks.forEach { tick ->
                val tx = pad + span * tick.toFloat()
                drawLine(
                    text.copy(alpha = 0.45f),
                    Offset(tx, y - 5.dp.toPx()),
                    Offset(tx, y + 5.dp.toPx()),
                    1.5.dp.toPx(),
                )
            }
            val thumbW = 4.dp.toPx()
            val thumbH = 24.dp.toPx()
            drawRoundRect(
                accent,
                topLeft = Offset(x - thumbW / 2, y - thumbH / 2),
                size = Size(thumbW, thumbH),
                cornerRadius = CornerRadius(thumbW / 2),
            )
        }
        if (dragging) {
            Text(
                text = label(shown),
                color = OnNovelAccent,
                style = MaterialTheme.typography.labelSmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier
                    .offset(y = (-34).dp)
                    .background(NovelAccent, RoundedCornerShape(6.dp))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
            )
        }
    }
}

private val THUMB_PAD = 10.dp
