package mihon.feature.tv

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Card
import androidx.tv.material3.CardDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.ui.download.DownloadQueueViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import yorin.designsystem.theme.YorinFocusTokens
import kotlin.math.roundToInt

/** The manga download queue on TV: the phone screen reorders by dragging, which the remote can't. */
class TvDownloadQueueScreen : Screen() {

    @Composable
    override fun Content() {
        val viewModel = metroViewModel<DownloadQueueViewModel>()
        val sections by viewModel.state.collectAsStateWithLifecycle()
        val running by viewModel.isDownloaderRunning.collectAsStateWithLifecycle()
        var acting by remember { mutableStateOf<Download?>(null) }
        val downloads = remember(sections) { sections.flatMap { it.downloads }.associateBy { it.chapter.id } }
        val groups = remember(sections) {
            sections.map { section ->
                TvDownloadSectionData(
                    id = section.id,
                    name = section.name,
                    downloads = section.downloads.map { download ->
                        TvDownloadCardData(
                            id = download.chapter.id,
                            mangaTitle = download.manga.title,
                            chapterName = download.chapter.name,
                            cover = download.manga.asMangaCover(),
                            detail = null,
                            progress = null,
                            isError = false,
                        )
                    },
                )
            }
        }
        TvTheme {
            TvDownloadQueueContent(
                sections = groups,
                running = running,
                onToggle = { if (running) viewModel.pauseDownloads() else viewModel.startDownloads() },
                onCancelAll = viewModel::clearQueue,
                onActions = { acting = downloads.getValue(it) },
                liveCard = { card ->
                    val download = downloads.getValue(card.id)
                    val status by download.statusFlow.collectAsState()
                    when (status) {
                        Download.State.DOWNLOADING -> {
                            val progress by download.progressFlow.collectAsState(0)
                            card.copy(
                                detail = download.pages?.let {
                                    stringResource(
                                        MR.strings.chapter_downloading_progress,
                                        download.downloadedImages,
                                        it.size,
                                    )
                                },
                                progress = (progress / 100f).coerceIn(0f, 1f),
                            )
                        }
                        Download.State.ERROR -> card.copy(isError = true)
                        else -> card
                    }
                },
            )
            acting?.let { download ->
                TvChoicePanel(
                    title = "${download.manga.title} · ${download.chapter.name}",
                    choices = listOf(
                        "top" to stringResource(MR.strings.action_move_to_top),
                        "bottom" to stringResource(MR.strings.action_move_to_bottom),
                        "seriesTop" to stringResource(MR.strings.action_move_to_top_all_for_series),
                        "seriesBottom" to stringResource(MR.strings.action_move_to_bottom_all_for_series),
                        "cancel" to stringResource(MR.strings.action_cancel),
                        "cancelSeries" to stringResource(MR.strings.cancel_all_for_series),
                    ),
                    current = null,
                    onDismissRequest = { acting = null },
                ) { choice ->
                    acting = null
                    when (choice) {
                        "top" -> viewModel.move(download, toTop = true)
                        "bottom" -> viewModel.move(download, toTop = false)
                        "seriesTop" -> viewModel.moveSeries(download, toTop = true)
                        "seriesBottom" -> viewModel.moveSeries(download, toTop = false)
                        "cancel" -> viewModel.cancel(listOf(download))
                        "cancelSeries" -> viewModel.cancelSeries(download)
                    }
                }
            }
        }
    }
}

internal data class TvDownloadCardData(
    val id: Long,
    val mangaTitle: String,
    val chapterName: String,
    val cover: Any?,
    val detail: String?,
    val progress: Float?,
    val isError: Boolean,
)

internal data class TvDownloadSectionData(val id: Long, val name: String, val downloads: List<TvDownloadCardData>)

@Composable
internal fun TvDownloadQueueContent(
    sections: List<TvDownloadSectionData>,
    running: Boolean,
    onToggle: () -> Unit,
    onCancelAll: () -> Unit,
    onActions: (Long) -> Unit,
    liveCard: @Composable (TvDownloadCardData) -> TvDownloadCardData = { it },
) {
    val first = remember { FocusRequester() }
    val listFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        withFrameNanos {}
        runCatching { first.requestFocus() }
    }
    var selected by remember { mutableStateOf<Long?>(null) }
    val cards = remember(sections) { sections.flatMap { it.downloads }.associateBy { it.id } }
    val active = cards[selected] ?: cards.values.firstOrNull()
    val focused = remember(active) {
        active?.let { TvItem(key = it.id.toString(), title = it.mangaTitle, image = it.cover, onClick = {}) }
    }
    Box(Modifier.fillMaxSize().background(TvBackground).tvKeepFocus(listFocus)) {
        TvBackdrop(focused)
        TvFocusPadding(36.dp) {
            LazyColumn(
                modifier = Modifier.fillMaxSize().focusRequester(listFocus).focusGroup(),
                contentPadding = PaddingValues(
                    start = YorinFocusTokens.SafeHorizontal,
                    end = YorinFocusTokens.SafeHorizontal,
                    top = YorinFocusTokens.SafeVertical,
                    bottom = YorinFocusTokens.SafeVertical + 32.dp,
                ),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item(key = "title") {
                    Column {
                        Text(
                            stringResource(MR.strings.media_mode_manga).uppercase(),
                            style = TvEyebrow,
                            color = TvAccents.Manga,
                        )
                        Text(
                            stringResource(MR.strings.label_download_queue),
                            style = MaterialTheme.typography.displaySmall,
                            modifier = Modifier.padding(vertical = 6.dp),
                        )
                        val status = stringResource(if (running) MR.strings.ext_downloading else MR.strings.paused)
                        val count = pluralStringResource(MR.plurals.manga_num_chapters, cards.size, cards.size)
                        Text(
                            "$status · $count",
                            style = MaterialTheme.typography.bodyLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Row(
                            Modifier.padding(top = 18.dp, bottom = 22.dp),
                            horizontalArrangement = Arrangement.spacedBy(16.dp),
                        ) {
                            TvButton(
                                stringResource(if (running) MR.strings.action_pause else MR.strings.action_resume),
                                if (running) {
                                    MaterialSymbols.RoundedFilled.Pause
                                } else {
                                    MaterialSymbols.RoundedFilled.PlayArrow
                                },
                                onClick = onToggle,
                                modifier = Modifier.focusRequester(first),
                                accent = if (running) null else TvAccents.Manga,
                            )
                            if (cards.isNotEmpty()) {
                                TvButton(
                                    stringResource(MR.strings.action_cancel_all),
                                    MaterialSymbols.Rounded.Close,
                                    onClick = onCancelAll,
                                )
                            }
                        }
                    }
                }
                if (cards.isEmpty()) {
                    item(key = "empty") { TvEmpty(stringResource(MR.strings.information_no_downloads)) }
                }
                sections.forEach { section ->
                    item(key = "source:${section.id}") {
                        Text(
                            section.name,
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(bottom = 4.dp),
                        )
                    }
                    items(section.downloads, key = { it.id }) { card ->
                        DownloadCard(
                            data = liveCard(card),
                            onFocus = { selected = card.id },
                            onActions = { onActions(card.id) },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun DownloadCard(data: TvDownloadCardData, onFocus: () -> Unit, onActions: () -> Unit) {
    Card(
        onClick = onActions,
        onLongClick = onActions,
        modifier = Modifier.fillMaxWidth().onFocusChanged { if (it.isFocused) onFocus() }.tvMenuKey(onActions),
        shape = CardDefaults.shape(RoundedCornerShape(12.dp)),
        colors = CardDefaults.colors(
            containerColor = Color(0xFF181A22),
            focusedContainerColor = Color(0xFF1E212E),
        ),
        scale = CardDefaults.scale(focusedScale = 1.02f),
        border = tvFocusBorder(),
        glow = tvFocusGlow(TvAccents.Manga),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(14.dp),
            horizontalArrangement = Arrangement.spacedBy(18.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AsyncImage(
                model = data.cover,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.size(56.dp, 84.dp).clip(RoundedCornerShape(8.dp)),
            )
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    data.mangaTitle,
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    listOfNotNull(data.chapterName, data.detail).joinToString(" · "),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (!data.isError) {
                    val progress by animateFloatAsState(data.progress ?: 0f, label = "downloadProgress")
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .height(6.dp)
                            .clip(RoundedCornerShape(3.dp))
                            .background(Color.White.copy(alpha = 0.16f)),
                    ) {
                        Box(
                            Modifier
                                .fillMaxHeight()
                                .fillMaxWidth(progress.coerceIn(0f, 1f))
                                .background(TvAccents.Manga),
                        )
                    }
                }
            }
            val status = when {
                data.isError -> stringResource(MR.strings.chapter_error)
                data.progress != null -> "${(data.progress * 100).roundToInt()}%"
                else -> stringResource(MR.strings.media_download_queued)
            }
            Text(
                status,
                style = MaterialTheme.typography.labelLarge,
                color = if (data.isError) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface,
                modifier = Modifier
                    .background(Color.Black.copy(alpha = 0.35f), RoundedCornerShape(50))
                    .padding(horizontal = 14.dp, vertical = 6.dp),
            )
        }
    }
}
