package mihon.feature.tv

import android.app.usage.StorageStatsManager
import android.os.storage.StorageManager
import android.text.format.Formatter
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Text
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.ui.download.DownloadQueueViewModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import logcat.LogPriority
import mihon.app.di.appGraph
import mihon.feature.media.download.DownloadAction
import mihon.feature.media.download.DownloadPhase
import mihon.feature.media.download.DownloadQueue
import mihon.feature.media.download.MediaDownloadItem
import mihon.feature.media.download.ui.actionLabel
import mihon.feature.media.download.ui.phaseLabel
import mihon.feature.media.ui.library.episodeLabel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Download
import shiori.domain.media.model.MediaKind
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import yorin.designsystem.theme.YorinFocusTokens
import java.io.IOException
import kotlin.math.roundToInt

class TvDownloadQueueScreen : Screen() {

    @Composable
    override fun Content() {
        TvTheme { TvDownloadsPage() }
    }
}

@Composable
fun TvDownloadsPage() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val items = rememberTvItems()
    val media = context.appGraph.mediaDownloads
    LaunchedEffect(media) { media.start() }
    val videos by media.items.collectAsStateWithLifecycle()
    val paused by media.allPaused.collectAsStateWithLifecycle()
    var selected by remember { mutableStateOf<Long?>(null) }
    var clearing by remember { mutableStateOf(false) }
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
    val pending = videos.filter { it.phase != DownloadPhase.DONE }
    val active = pending.any { it.phase.active }
    val playing = (running && downloads.isNotEmpty()) || (active && !paused)
    TvDownloadQueueContent(
        sections = groups,
        running = playing,
        videos = videos,
        onVideo = { selected = it },
        onToggle = {
            if (downloads.isNotEmpty()) {
                if (playing) viewModel.pauseDownloads() else viewModel.startDownloads()
            }
            if (active) {
                if (playing) media.pauseAll() else media.resumeAll()
            }
        },
        onCancelAll = { clearing = true },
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
    videos.firstOrNull { it.info.episodeId == selected }?.let { video ->
        val actions = DownloadQueue.actions(video.phase).map { it.name to stringResource(actionLabel(it)) }
        val play = listOf("play" to stringResource(MR.strings.media_play))
        TvChoicePanel(
            title = video.info.title,
            choices = if (video.phase == DownloadPhase.DONE) play + actions else actions,
            current = null,
            onDismissRequest = { selected = null },
        ) { choice ->
            selected = null
            if (choice == "play") {
                scope.launch {
                    val title = context.appGraph.mediaRepository.getById(video.info.mediaId) ?: return@launch
                    try {
                        context.appGraph.mediaPlaybackLauncher.play(context, title, video.info.episodeId)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        items.details(title)
                    }
                }
            } else {
                media.act(video.info.episodeId, DownloadAction.valueOf(choice))
            }
        }
    }
    if (clearing) {
        TvChoicePanel(
            title = stringResource(MR.strings.action_cancel_all),
            choices = listOf("cancel" to stringResource(MR.strings.action_cancel_all)),
            current = null,
            onDismissRequest = { clearing = false },
        ) {
            clearing = false
            if (downloads.isNotEmpty()) viewModel.clearQueue()
            pending.forEach { media.act(it.info.episodeId, DownloadAction.CANCEL) }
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
    videos: List<MediaDownloadItem> = emptyList(),
    onVideo: (Long) -> Unit = {},
    liveCard: @Composable (TvDownloadCardData) -> TvDownloadCardData = { it },
) {
    val first = remember { FocusRequester() }
    val empty = sections.all { it.downloads.isEmpty() } && videos.isEmpty()
    val (pending, done) = videos.partition { it.phase != DownloadPhase.DONE }
    val hasChapters = sections.any { it.downloads.isNotEmpty() }
    val canToggle = hasChapters || pending.any { it.phase.active }
    val canClear = hasChapters || pending.isNotEmpty()
    LaunchedEffect(empty) {
        if (!empty) {
            withFrameNanos {}
            runCatching { first.requestFocus() }
        }
    }
    LazyColumn(
        modifier = Modifier.fillMaxSize().background(TvPalette.Ground),
        contentPadding = PaddingValues(
            start = LocalTvContentStart.current,
            end = YorinFocusTokens.SafeHorizontal,
            top = YorinFocusTokens.SafeVertical,
            bottom = YorinFocusTokens.SafeVertical,
        ),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        item("title") {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    stringResource(MR.strings.media_downloads_title),
                    style = TvType.Title,
                    color = TvPalette.TextPrimary,
                    modifier = Modifier.weight(1f),
                )
                if (canToggle) {
                    TvPillButton(
                        stringResource(
                            if (running) {
                                MR.strings.media_downloads_pause_all
                            } else {
                                MR.strings.media_downloads_resume_all
                            },
                        ),
                        onToggle,
                        modifier = Modifier.focusRequester(first),
                    )
                }
                if (canClear) {
                    TvPillButton(
                        stringResource(MR.strings.action_cancel_all),
                        onCancelAll,
                        modifier = if (canToggle) Modifier else Modifier.focusRequester(first),
                    )
                }
            }
        }
        item("storage") { DownloadStorage(videos.sumOf { it.bytes }) }
        if (empty) {
            item("empty") {
                TvEmptyState(
                    title = stringResource(MR.strings.tvui_downloads_empty),
                    subtitle = stringResource(MR.strings.tvui_downloads_empty_hint),
                    icon = MaterialSymbols.Rounded.Download,
                )
            }
        }
        items(pending, key = { "video:${it.id}" }) { video ->
            VideoDownloadCard(video, onClick = { onVideo(video.info.episodeId) })
        }
        sections.forEach { section ->
            items(section.downloads, key = { "chapter:${it.id}" }) { card ->
                val data = liveCard(card)
                val status = stringResource(
                    if (data.isError) MR.strings.chapter_error else MR.strings.media_download_queued,
                )
                DownloadCard(
                    title = data.mangaTitle,
                    subtitle = listOfNotNull(data.chapterName, section.name, data.detail?.takeUnless { it == status })
                        .joinToString(" · "),
                    cover = data.cover,
                    progress = data.progress?.takeIf { !data.isError && it > 0f },
                    status = status,
                    accent = if (data.isError) TvPalette.Danger else TvAccents.Manga,
                    onClick = { onActions(data.id) },
                )
            }
        }
        items(done, key = { "video:${it.id}" }) { video ->
            VideoDownloadCard(
                video,
                onClick = { onVideo(video.info.episodeId) },
                modifier = if (!canClear && video == done.first()) Modifier.focusRequester(first) else Modifier,
            )
        }
    }
}

@Composable
private fun DownloadStorage(videoBytes: Long) {
    val context = LocalContext.current
    var storage by remember { mutableStateOf<Triple<Long, Long, Long>?>(null) }
    LaunchedEffect(videoBytes / (16 * 1024 * 1024)) {
        storage = withContext(Dispatchers.IO) {
            val volume = context.getExternalFilesDir(null) ?: context.filesDir
            val total = volume.totalSpace
            val appBytes = try {
                val uuid = context.getSystemService(StorageManager::class.java)?.getUuidForPath(volume)
                val stats = context.getSystemService(StorageStatsManager::class.java)
                if (uuid != null && stats != null) {
                    val usage = stats.queryStatsForUid(uuid, context.applicationInfo.uid)
                    usage.appBytes + usage.dataBytes
                } else {
                    videoBytes
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e)
                videoBytes
            }
            Triple(total, total - volume.usableSpace, appBytes)
        }
    }
    val (total, used, appBytes) = storage ?: return
    if (total <= 0) return
    Row(
        Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val app = appBytes.coerceIn(0L, used)
        val other = used - app
        val free = total - used
        Row(Modifier.weight(1f).height(9.dp).clip(RoundedCornerShape(50)).background(TvPalette.TrackOff)) {
            if (app > 0) {
                Box(Modifier.fillMaxHeight().weight(app.toFloat()).background(LocalTvAccent.current))
            }
            if (other > 0) {
                Box(Modifier.fillMaxHeight().weight(other.toFloat()).background(TvPalette.TextMuted))
            }
            if (free > 0) Box(Modifier.fillMaxHeight().weight(free.toFloat()))
        }
        Text(
            stringResource(MR.strings.tvui_downloads_storage_used, Formatter.formatShortFileSize(context, used)),
            style = TvType.Caption,
            color = TvPalette.TextSecondary,
        )
    }
}

@Composable
private fun VideoDownloadCard(video: MediaDownloadItem, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val info = video.info
    val kind = MediaKind.from(info.kind)
    val label = episodeLabel(info.season, info.episodeNumber).takeUnless { kind == MediaKind.MOVIE }
    val size = Formatter.formatShortFileSize(LocalContext.current, video.bytes)
    val active = video.phase == DownloadPhase.DOWNLOADING
    DownloadCard(
        title = listOfNotNull(info.title, label).joinToString(" · "),
        subtitle = listOfNotNull(
            info.episodeName,
            info.quality,
            size.takeIf { video.bytes > 0 && video.phase != DownloadPhase.DONE },
        ).joinToString(" · "),
        cover = info.still ?: info.cover,
        progress = video.progress?.takeIf { active && it > 0f },
        status = when {
            video.phase == DownloadPhase.DONE -> size
            active && (video.progress ?: 0f) <= 0f -> stringResource(MR.strings.media_download_queued)
            else -> stringResource(phaseLabel(video.phase))
        },
        accent = when {
            video.phase == DownloadPhase.FAILED -> TvPalette.Danger
            kind == MediaKind.ANIME -> TvAccents.Anime
            else -> TvAccents.Movies
        },
        onClick = onClick,
        modifier = modifier,
        wide = true,
    )
}

@Composable
private fun DownloadCard(
    title: String,
    subtitle: String,
    cover: Any?,
    progress: Float?,
    status: String,
    accent: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    wide: Boolean = false,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    Row(
        modifier.fillMaxWidth()
            .tvFocusGapRing(focused, cornerRadius = 14.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(if (focused) TvPalette.CardElevated else TvPalette.Panel)
            .tvMenuKey(onClick)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(18.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        AsyncImage(
            model = cover,
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.size(if (wide) 112.dp else 48.dp, if (wide) 63.dp else 72.dp)
                .clip(RoundedCornerShape(8.dp)).background(TvPalette.CardSurface),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                title,
                style = TvType.RowHeader,
                color = TvPalette.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                subtitle,
                style = TvType.Caption,
                color = TvPalette.TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (progress != null) {
            val fraction by animateFloatAsState(progress.coerceIn(0f, 1f), label = "downloadProgress")
            Box(Modifier.width(200.dp).height(6.dp).clip(RoundedCornerShape(50)).background(TvPalette.TrackOff)) {
                Box(Modifier.fillMaxHeight().fillMaxWidth(fraction).background(accent, RoundedCornerShape(50)))
            }
        }
        Text(
            if (progress == null) {
                status
            } else {
                stringResource(MR.strings.media_download_percent, (progress * 100).roundToInt())
            },
            style = TvType.Label,
            color = if (progress != null || accent == TvPalette.Danger) accent else TvPalette.TextSecondary,
            maxLines = 1,
        )
    }
}
