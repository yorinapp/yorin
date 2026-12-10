package mihon.feature.novels.reader

import android.graphics.Bitmap
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import mihon.feature.novels.PdfBook
import mihon.feature.novels.PdfFit
import mihon.feature.novels.PdfLayoutMode
import mihon.feature.novels.PdfSpread
import mihon.feature.novels.PdfTheme
import mihon.feature.novels.PdfView
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PdfSheets(model: NovelPdfModel, book: PdfBook) {
    if (model.sheet == NovelPdfModel.Sheet.NONE) return
    ModalBottomSheet(
        onDismissRequest = { model.sheet = NovelPdfModel.Sheet.NONE },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        when (model.sheet) {
            NovelPdfModel.Sheet.VIEW -> PdfViewSheet(model)
            NovelPdfModel.Sheet.PAGES -> PdfPagesSheet(model, book)
            NovelPdfModel.Sheet.SEARCH -> PdfSearchSheet(model)
            NovelPdfModel.Sheet.NONE -> Unit
        }
    }
}

@Composable
private fun <T> Choice(
    title: String,
    options: List<T>,
    selected: T,
    label: @Composable (T) -> String,
    onSelect: (T) -> Unit,
) {
    Column(Modifier.padding(vertical = 6.dp)) {
        Text(title, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(
            Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            options.forEach { option ->
                FilterChip(
                    selected = option == selected,
                    onClick = { onSelect(option) },
                    label = { Text(label(option)) },
                )
            }
        }
    }
}

/** Fit, layout, two pages, theme, brightness and margins. */
@Composable
private fun PdfViewSheet(model: NovelPdfModel) {
    val view = model.view
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 20.dp).padding(bottom = 16.dp)) {
        Choice(
            stringResource(MR.strings.novels_pdf_fit),
            PdfFit.entries,
            model.bookPrefs.fit,
            {
                stringResource(
                    if (it ==
                        PdfFit.PAGE
                    ) {
                        MR.strings.novels_pdf_fit_page
                    } else {
                        MR.strings.novels_pdf_fit_width
                    },
                )
            },
            model::setFit,
        )
        Choice(
            stringResource(MR.strings.novels_pdf_layout),
            PdfLayoutMode.entries,
            view.layout,
            {
                stringResource(
                    if (it ==
                        PdfLayoutMode.PAGED
                    ) {
                        MR.strings.novels_pdf_layout_paged
                    } else {
                        MR.strings.novels_pdf_layout_scroll
                    },
                )
            },
        ) { value -> model.updateView { it.copy(layout = value) } }
        if (view.layout == PdfLayoutMode.PAGED) {
            Choice(
                stringResource(MR.strings.novels_pdf_spread),
                PdfSpread.entries,
                view.spread,
                {
                    stringResource(
                        when (it) {
                            PdfSpread.AUTO -> MR.strings.novels_pdf_spread_auto
                            PdfSpread.OFF -> MR.strings.novels_pdf_spread_off
                            PdfSpread.ON -> MR.strings.novels_pdf_spread_on
                        },
                    )
                },
            ) { value -> model.updateView { it.copy(spread = value) } }
            SwitchRow(stringResource(MR.strings.novels_pdf_cover_alone), view.coverAlone) { value ->
                model.updateView { it.copy(coverAlone = value) }
            }
            SwitchRow(stringResource(MR.strings.novels_pdf_crop), view.crop) { value ->
                model.updateView { it.copy(crop = value) }
            }
        }
        Choice(
            stringResource(MR.strings.novels_pdf_theme),
            PdfTheme.entries,
            view.theme,
            {
                stringResource(
                    when (it) {
                        PdfTheme.PAPER -> MR.strings.novels_theme_paper
                        PdfTheme.SEPIA -> MR.strings.novels_theme_sepia
                        PdfTheme.NIGHT -> MR.strings.novels_theme_night
                        PdfTheme.BLACK -> MR.strings.novels_theme_black
                    },
                )
            },
        ) { value -> model.updateView { it.copy(theme = value) } }
        Text(
            stringResource(MR.strings.novels_pdf_brightness),
            style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(top = 6.dp),
        )
        Slider(
            value = view.brightness,
            onValueChange = { value -> model.updateView { it.copy(brightness = PdfView.clampBrightness(value)) } },
            valueRange = PdfView.MIN_BRIGHTNESS..PdfView.MAX_BRIGHTNESS,
        )
    }
}

@Composable
private fun SwitchRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable { onChange(!checked) }.padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

/** The bookmarks (when the PDF has any) and the pages as a grid of small renders. */
@Composable
private fun PdfPagesSheet(model: NovelPdfModel, book: PdfBook) {
    var contents by remember { mutableStateOf(model.outline.isNotEmpty()) }
    Column {
        if (model.outline.isNotEmpty()) {
            Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilterChip(
                    selected = contents,
                    onClick = { contents = true },
                    label = { Text(stringResource(MR.strings.novels_pdf_contents)) },
                )
                FilterChip(
                    selected = !contents,
                    onClick = { contents = false },
                    label = { Text(stringResource(MR.strings.novels_pdf_thumbnails)) },
                )
            }
        }
        if (contents && model.outline.isNotEmpty()) PdfContentsList(model) else PdfThumbnails(model, book)
    }
}

@Composable
private fun PdfContentsList(model: NovelPdfModel) {
    val entries = model.outline
    val here = entries.indexOfLast { it.page <= model.page }
    val list = rememberLazyListState(initialFirstVisibleItemIndex = here.coerceAtLeast(0))
    LazyColumn(state = list, modifier = Modifier.fillMaxWidth().heightIn(max = 560.dp).navigationBarsPadding()) {
        items(entries.size) { i ->
            val entry = entries[i]
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable {
                        model.goTo(entry.page)
                        model.sheet = NovelPdfModel.Sheet.NONE
                    }
                    .padding(start = (16 + entry.level * 16).dp, end = 16.dp, top = 12.dp, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    entry.title,
                    style = MaterialTheme.typography.bodyLarge,
                    color = if (i == here) IosColors.Novels else MaterialTheme.colorScheme.onSurface,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    "${entry.page + 1}",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 12.dp),
                )
            }
        }
    }
}

@Composable
private fun PdfThumbnails(model: NovelPdfModel, book: PdfBook) {
    val grid = rememberLazyGridState(initialFirstVisibleItemIndex = model.page)
    LazyVerticalGrid(
        columns = GridCells.Adaptive(96.dp),
        state = grid,
        contentPadding = androidx.compose.foundation.layout.PaddingValues(12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        modifier = Modifier.fillMaxWidth().heightIn(max = 560.dp).navigationBarsPadding(),
    ) {
        items((0 until book.pageCount).toList(), key = { it }) { index ->
            val thumb by produceState<Bitmap?>(model.thumbnails.get(index), book, index) {
                if (value == null) {
                    value = runCatching { book.render(index, THUMBNAIL_WIDTH) }.getOrNull()
                    value?.let { model.thumbnails.put(index, it) }
                }
            }
            val here = index == model.page
            Column(
                Modifier.clickable {
                    model.goTo(index)
                    model.sheet = NovelPdfModel.Sheet.NONE
                },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .aspectRatio(thumb?.let { it.width.toFloat() / it.height } ?: 0.7f)
                        .clip(RoundedCornerShape(4.dp))
                        .border(
                            if (here) {
                                BorderStroke(
                                    2.dp,
                                    IosColors.Novels,
                                )
                            } else {
                                BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
                            },
                            RoundedCornerShape(4.dp),
                        ),
                ) {
                    thumb?.let {
                        Image(
                            it.asImageBitmap(),
                            null,
                            contentScale = ContentScale.Fit,
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                }
                Text(
                    "${index + 1}",
                    style = MaterialTheme.typography.labelSmall,
                    color = if (here) IosColors.Novels else MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
        }
    }
}

/** A search over the text of every page (platform renderer, Android 15 and later), with the pages that match. */
@Composable
private fun PdfSearchSheet(model: NovelPdfModel) {
    var text by remember { mutableStateOf(model.searchQuery) }
    LaunchedEffect(text) {
        if (text != model.searchQuery) {
            delay(SEARCH_DEBOUNCE_MS)
            model.search(text)
        }
    }
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 16.dp).padding(bottom = 12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = text,
                onValueChange = { text = it },
                singleLine = true,
                placeholder = { Text(stringResource(MR.strings.novels_pdf_search_hint)) },
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                modifier = Modifier.weight(1f),
            )
            TextButton(onClick = {
                text = ""
                model.search("")
            }) { Text(stringResource(MR.strings.novels_pdf_search_clear)) }
        }
        val results = model.matches.entries.toList()
        if (results.isEmpty() && !model.searching && text.trim().length >= PdfView.MIN_SEARCH) {
            Text(
                stringResource(MR.strings.novels_pdf_search_none),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(vertical = 16.dp),
            )
        }
        LazyColumn(Modifier.heightIn(max = 420.dp)) {
            items(results.size, key = { results[it].key }) { i ->
                val (page, hits) = results[i]
                Text(
                    stringResource(MR.strings.novels_pdf_search_result, page + 1, hits.size),
                    style = MaterialTheme.typography.bodyLarge,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable {
                            model.goTo(page)
                            model.sheet = NovelPdfModel.Sheet.NONE
                        }
                        .padding(vertical = 12.dp),
                )
            }
        }
    }
}

private const val THUMBNAIL_WIDTH = 240
private const val SEARCH_DEBOUNCE_MS = 300L
