package mihon.feature.novels.reader

import android.text.format.DateFormat
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import mihon.app.di.appGraph
import mihon.feature.novels.NovelContents
import mihon.feature.novels.ui.NovelContentRow
import mihon.feature.novels.ui.novelAccentText
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.Delete
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.rounded.KeyboardArrowUp
import shiori.domain.novel.model.NovelAnnotation
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvInitialFocus
import java.util.Date

/** The highlight palette of the shared reader (`HIGHLIGHT_COLOURS`). */
internal val HIGHLIGHT_COLOURS = listOf(Color(0xFFFFD54A), Color(0xFF6FD08C), Color(0xFF5AA9F0), Color(0xFFF27BB0))

/** Contents, Bookmarks and Highlights of the book; a tap opens the place, and the current entry shows first. */
@Composable
internal fun NovelContentsSheet(model: NovelReaderModel, initialTab: Int, onDismiss: () -> Unit) {
    var tab by rememberSaveable { mutableIntStateOf(initialTab) }
    val wpm = LocalContext.current.appGraph.novelPreferences.wordsPerMinute
    AdaptiveSheet(onDismissRequest = onDismiss, tabletMaxWidth = 560.dp) {
        Column(Modifier.padding(top = 16.dp)) {
            SegmentedPicker(
                options = listOf(
                    stringResource(MR.strings.novels_rd_tab_contents),
                    stringResource(MR.strings.novels_rd_tab_bookmarks),
                    stringResource(MR.strings.novels_rd_tab_highlights),
                ),
                selectedIndex = tab,
                onSelect = { tab = it },
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
            )
            when (tab) {
                0 -> ContentsTab(model, wpm) {
                    onDismiss()
                    model.goTo(it)
                }
                else -> AnnotationsTab(model, highlights = tab == 2) {
                    onDismiss()
                    model.openAnnotation(it)
                }
            }
        }
    }
}

@Composable
private fun ContentsTab(model: NovelReaderModel, wpm: Double, onOpen: (Int) -> Unit) {
    val rows = remember(model.chapters, model.toc, model.bookWords, model.index) {
        if (model.isBook) {
            val refs = model.chapters.map {
                NovelContents.ChapterRef(
                    it.id,
                    it.url,
                    it.read,
                    it.progress,
                    it.number.toInt(),
                    model.bookWords[it.id] ?: 0,
                )
            }
            NovelContents.rows(NovelContents.build(model.toc, refs), model.chapter?.id, wpm)
        } else {
            model.chapters.mapIndexed { i, c ->
                NovelContents.Row(
                    c.name,
                    1,
                    when {
                        c.read -> NovelContents.ReadState.READ
                        c.progress > 0 -> NovelContents.ReadState.CURRENT
                        else -> NovelContents.ReadState.UNREAD
                    },
                    c.progress,
                    null,
                    c.id,
                    i == model.index,
                    null,
                )
            }
        }
    }
    val state = rememberLazyListState()
    LaunchedEffect(rows) {
        val at = rows.indexOfFirst { it.current }
        if (at > 2) state.scrollToItem(at - 2)
    }
    LazyColumn(state = state, modifier = Modifier.heightIn(max = 520.dp)) {
        itemsIndexed(rows, key = { i, _ -> i }) { _, row ->
            NovelContentRow(
                row = row,
                onClick = row.chapterId?.let { id ->
                    { onOpen(model.chapters.indexOfFirst { it.id == id }) }
                },
            )
        }
    }
}

@Composable
private fun AnnotationsTab(model: NovelReaderModel, highlights: Boolean, onOpen: (NovelAnnotation) -> Unit) {
    val kind = if (highlights) NovelAnnotation.KIND_HIGHLIGHT else NovelAnnotation.KIND_BOOKMARK
    val order = remember(model.chapters) { model.chapters.mapIndexed { i, c -> c.url to i }.toMap() }
    val items = model.annotations.filter { it.kind == kind }.sortedBy { order[it.chapterUrl] ?: Int.MAX_VALUE }
    val context = LocalContext.current
    if (items.isEmpty()) {
        Text(
            text = stringResource(
                if (highlights) MR.strings.novels_rd_no_highlights else MR.strings.novels_rd_no_bookmarks,
            ),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(32.dp),
        )
        return
    }
    LazyColumn(Modifier.heightIn(max = 520.dp)) {
        itemsIndexed(items, key = { _, a -> a.id }) { _, a ->
            val chapter = model.chapters.firstOrNull { it.url == a.chapterUrl }?.name.orEmpty()
            // Delete beside the row, not inside it: the D-pad cannot move into a focused row's own buttons.
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                Row(
                    modifier = Modifier.weight(1f).clickable {
                        onOpen(a)
                    }.padding(start = 16.dp, top = 8.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    if (highlights) {
                        Box(
                            Modifier.padding(top = 4.dp, end = 12.dp).size(14.dp)
                                .background(HIGHLIGHT_COLOURS[a.color.toInt().coerceIn(0, 3)], CircleShape),
                        )
                    }
                    Column(Modifier.weight(1f)) {
                        Text(
                            text = a.text.ifBlank { chapter },
                            fontFamily = FontFamily.Serif,
                            style = MaterialTheme.typography.bodyMedium,
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (a.note.isNotBlank()) {
                            Text(
                                a.note,
                                style = MaterialTheme.typography.bodySmall,
                                color = novelAccentText(),
                                maxLines = 3,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Text(
                            text = listOf(chapter, DateFormat.getMediumDateFormat(context).format(Date(a.updatedAt)))
                                .filter { it.isNotBlank() }.joinToString(" · "),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                IconButton(onClick = { model.deleteAnnotation(a) }, modifier = Modifier.padding(top = 8.dp)) {
                    Icon(MaterialSymbols.Rounded.Delete, stringResource(MR.strings.novels_rd_delete))
                }
            }
        }
    }
}

/** The search bar under the top: query, results grouped by chapter, previous and next match of the open chapter. */
@Composable
internal fun NovelSearchPanel(model: NovelReaderModel, background: Color, text: Color) {
    Column(Modifier.fillMaxSize().background(background).systemBarsPadding()) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(horizontal = 4.dp)) {
            IconButton(onClick = model::closeSearch) {
                Icon(MaterialSymbols.Rounded.Close, stringResource(MR.strings.novels_rd_search_close), tint = text)
            }
            androidx.compose.foundation.text.BasicTextField(
                value = model.searchQuery,
                onValueChange = model::searchChanged,
                singleLine = true,
                textStyle = MaterialTheme.typography.bodyLarge.copy(color = text),
                cursorBrush = androidx.compose.ui.graphics.SolidColor(NovelAccent),
                modifier = Modifier.weight(1f).then(tvInitialFocus()).padding(vertical = 12.dp),
                decorationBox = { inner ->
                    Box {
                        if (model.searchQuery.isEmpty()) {
                            Text(
                                stringResource(MR.strings.novels_rd_search_hint),
                                color = text.copy(alpha = 0.5f),
                                style = MaterialTheme.typography.bodyLarge,
                            )
                        }
                        inner()
                    }
                },
            )
            if (model.matchCount > 0) {
                Text(
                    stringResource(MR.strings.novels_rd_search_count, model.matchAt + 1, model.matchCount),
                    color = text.copy(alpha = 0.7f),
                    style = MaterialTheme.typography.labelMedium,
                )
                IconButton(onClick = { model.stepMatch(-1) }) {
                    Icon(
                        MaterialSymbols.Rounded.KeyboardArrowUp,
                        stringResource(MR.strings.novels_rd_search_prev),
                        tint = text,
                    )
                }
                IconButton(onClick = { model.stepMatch(1) }) {
                    Icon(
                        MaterialSymbols.Rounded.KeyboardArrowDown,
                        stringResource(MR.strings.novels_rd_search_next),
                        tint = text,
                    )
                }
            }
        }
        if (!model.isBook) {
            Text(
                stringResource(MR.strings.novels_rd_search_scope_web),
                color = text.copy(alpha = 0.6f),
                style = MaterialTheme.typography.labelSmall,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
        if (model.searching) {
            CircularProgressIndicator(Modifier.padding(16.dp).size(20.dp), strokeWidth = 2.dp, color = text)
        }
        val empty = !model.searching && searchValid(model.searchQuery) && model.searchResults.isEmpty()
        if (empty) {
            Text(
                stringResource(MR.strings.novels_rd_search_none),
                color = text.copy(alpha = 0.7f),
                modifier = Modifier.padding(16.dp),
            )
        }
        if (model.searchFailed > 0) {
            Text(
                stringResource(MR.strings.novels_rd_search_failed, model.searchFailed),
                color = text.copy(alpha = 0.6f),
                style = MaterialTheme.typography.labelSmall,
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
        LazyColumn(Modifier.weight(1f)) {
            model.searchResults.forEach { group ->
                item(key = "g${group.chapterId}") {
                    Text(
                        "${group.name} · " +
                            pluralStringResource(MR.plurals.novels_rd_results, group.hits.size, group.hits.size),
                        color = text.copy(alpha = 0.7f),
                        style = MaterialTheme.typography.labelMedium,
                        modifier = Modifier.padding(start = 16.dp, top = 12.dp, bottom = 4.dp),
                    )
                }
                itemsIndexed(group.hits, key = { _, hit -> "h${group.chapterId}-${hit.ordinal}" }) { _, hit ->
                    Text(
                        text = buildAnnotatedString {
                            append(hit.before)
                            withStyle(
                                SpanStyle(
                                    fontWeight = FontWeight.Bold,
                                    background = NovelAccent.copy(alpha = 0.4f),
                                ),
                            ) {
                                append(hit.hit)
                            }
                            append(hit.after)
                        },
                        color = text,
                        fontFamily = FontFamily.Serif,
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                model.openHit(group.chapterId, hit.ordinal)
                                model.searchOpen = false
                            }
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                    )
                }
            }
        }
    }
}

private fun searchValid(query: String) = mihon.feature.novels.NovelBookSearch.valid(query)

/** "You finished <book>": Rate (with a tracker), Mark finished, Read again and Back to the book. */
@Composable
internal fun NovelEndCard(
    model: NovelReaderModel,
    background: Color,
    text: Color,
    onBack: () -> Unit,
    onDismiss: () -> Unit,
) {
    var rating by remember { mutableStateOf(false) }
    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f)).clickable(onClick = onDismiss),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier
                .tvFocusOnEnter()
                .padding(24.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(background)
                .clickable(enabled = false) {}
                .padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                stringResource(MR.strings.novels_rd_finished_title, model.novel?.title.orEmpty()),
                color = text,
                fontFamily = FontFamily.Serif,
                style = MaterialTheme.typography.titleLarge,
                textAlign = TextAlign.Center,
            )
            if (model.tracked) {
                if (rating) {
                    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                        (1..10).forEach { score ->
                            TextButton(
                                onClick = {
                                    model.rate(score)
                                    rating = false
                                },
                                // The Rate button that held focus is gone.
                                modifier = if (score == 1) tvInitialFocus() else Modifier,
                            ) { Text("$score", color = text) }
                        }
                    }
                } else {
                    OutlinedButton(onClick = { rating = true }, modifier = tvInitialFocus()) {
                        Text(stringResource(MR.strings.novels_rd_rate), color = text)
                    }
                }
            }
            Button(
                onClick = model::markFinished,
                colors = ButtonDefaults.buttonColors(containerColor = NovelAccent, contentColor = OnNovelAccent),
            ) { Text(stringResource(MR.strings.novels_rd_mark_finished)) }
            OutlinedButton(onClick = model::readAgain) {
                Text(stringResource(MR.strings.novels_rd_read_again), color = text)
            }
            TextButton(onClick = onBack) {
                Text(stringResource(MR.strings.novels_rd_back_to_book), color = text)
            }
        }
    }
}
