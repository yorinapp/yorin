package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ListItem
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.ui.download.DownloadQueueViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.roundedfilled.Pause
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import yorin.designsystem.theme.YorinFocusTokens

/** The manga download queue on TV: the phone screen reorders by dragging, which the remote can't. */
class TvDownloadQueueScreen : Screen() {

    @Composable
    override fun Content() {
        val viewModel = metroViewModel<DownloadQueueViewModel>()
        val sections by viewModel.state.collectAsStateWithLifecycle()
        val running by viewModel.isDownloaderRunning.collectAsStateWithLifecycle()
        var acting by remember { mutableStateOf<Download?>(null) }
        val first = remember { FocusRequester() }
        LaunchedEffect(Unit) {
            withFrameNanos {}
            runCatching { first.requestFocus() }
        }

        TvTheme {
            Box(Modifier.fillMaxSize().background(TvBackground).tvKeepFocus(first)) {
                LazyColumn(
                    modifier = Modifier.fillMaxSize().focusGroup(),
                    contentPadding = PaddingValues(
                        start = YorinFocusTokens.SafeHorizontal,
                        end = YorinFocusTokens.SafeHorizontal,
                        top = YorinFocusTokens.SafeVertical,
                        bottom = YorinFocusTokens.SafeVertical,
                    ),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    item(key = "title") {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            Text(
                                stringResource(MR.strings.label_download_queue),
                                style = MaterialTheme.typography.headlineSmall,
                                modifier = Modifier.padding(end = 10.dp),
                            )
                            TvButton(
                                stringResource(if (running) MR.strings.action_pause else MR.strings.action_resume),
                                if (running) {
                                    MaterialSymbols.RoundedFilled.Pause
                                } else {
                                    MaterialSymbols.RoundedFilled.PlayArrow
                                },
                                onClick = { if (running) viewModel.pauseDownloads() else viewModel.startDownloads() },
                                modifier = Modifier.focusRequester(first),
                            )
                            if (sections.isNotEmpty()) {
                                TvButton(
                                    stringResource(MR.strings.action_cancel_all),
                                    MaterialSymbols.Rounded.Close,
                                    onClick = viewModel::clearQueue,
                                )
                            }
                        }
                    }
                    if (sections.isEmpty()) {
                        item(key = "empty") { TvEmpty(stringResource(MR.strings.information_no_downloads)) }
                    }
                    sections.forEach { section ->
                        item(key = "source:${section.id}") {
                            Text(
                                section.name,
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(top = 18.dp, bottom = 4.dp),
                            )
                        }
                        items(section.downloads, key = { it.chapter.id }) { download ->
                            DownloadRow(download, onActions = { acting = download })
                        }
                    }
                }
            }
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

@Composable
private fun DownloadRow(download: Download, onActions: () -> Unit) {
    val status by download.statusFlow.collectAsState()
    val progress by download.progressFlow.collectAsState(0)
    ListItem(
        selected = false,
        onClick = onActions,
        onLongClick = onActions,
        modifier = Modifier.fillMaxWidth().tvMenuKey(onActions),
        headlineContent = {
            Text(
                download.manga.title,
                style = MaterialTheme.typography.titleMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
        supportingContent = {
            // Read with the progress, which is what changes while the page count goes up.
            val detail = when (status) {
                Download.State.DOWNLOADING -> download.pages?.let {
                    stringResource(MR.strings.chapter_downloading_progress, download.downloadedImages, it.size)
                }
                Download.State.ERROR -> stringResource(MR.strings.chapter_error)
                else -> null
            }
            Column {
                Text(listOfNotNull(download.chapter.name, detail).joinToString(" · "), maxLines = 1)
                if (status == Download.State.DOWNLOADING) {
                    Box(Modifier.padding(top = 6.dp).fillMaxWidth().height(5.dp)) {
                        TvProgressBar(progress / 100f, TvAccents.Manga)
                    }
                }
            }
        },
        colors = ListItemDefaults.colors(
            focusedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
    )
}
