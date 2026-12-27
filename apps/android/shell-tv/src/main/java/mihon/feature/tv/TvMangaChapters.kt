package mihon.feature.tv

import android.text.format.DateUtils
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Card
import androidx.tv.material3.CardDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.ListItem
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import eu.kanade.presentation.components.relativeDateText
import eu.kanade.presentation.manga.components.ChapterDownloadAction
import eu.kanade.presentation.util.formatChapterNumber
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.ui.manga.ChapterList
import mihon.feature.details.MangaExtrasViewModel
import mihon.icons.custommaterialsymbols.CustomMaterialSymbols
import mihon.icons.custommaterialsymbols.rounded.DownloadArrow
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.CheckCircle
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.CombinedCircularProgressIndicator
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens

private const val CHAPTER_STRIP_SIZE = 16

@Composable
internal fun TvChapterStrip(
    chapters: List<ChapterList.Item>,
    nextChapterId: Long?,
    descending: Boolean,
    unreadCount: Int,
    totalChapterCount: Int,
    refreshing: Boolean,
    onClick: (Chapter) -> Unit,
    onMenu: (Long) -> Unit,
    onAll: () -> Unit,
) {
    val safe = YorinFocusTokens.SafeHorizontal
    Row(
        Modifier.padding(horizontal = safe),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Text(stringResource(MR.strings.chapters), style = MaterialTheme.typography.titleLarge)
        Text(
            listOfNotNull(
                stringResource(MR.strings.chapters_unread_count, unreadCount),
                "$totalChapterCount ${stringResource(MR.strings.label_total_chapters).lowercase()}",
                stringResource(MR.strings.loading).takeIf { refreshing },
            ).joinToString("  ·  "),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
    if (chapters.isEmpty()) {
        if (!refreshing) {
            Text(
                stringResource(MR.strings.no_chapters_error),
                style = MaterialTheme.typography.bodyLarge,
                modifier = Modifier.padding(horizontal = safe, vertical = 16.dp),
            )
        }
        return
    }

    val next = remember(chapters, nextChapterId) { chapters.indexOfFirst { it.id == nextChapterId }.coerceAtLeast(0) }
    val windowStart = if (descending) next - CHAPTER_STRIP_SIZE + 1 else next
    val start = windowStart.coerceIn(0, (chapters.size - CHAPTER_STRIP_SIZE).coerceAtLeast(0))
    val visible = chapters.subList(start, minOf(chapters.size, start + CHAPTER_STRIP_SIZE))
    val list = key(nextChapterId, descending) {
        rememberLazyListState(initialFirstVisibleItemIndex = next - start)
    }
    LazyRow(
        state = list,
        modifier = Modifier.tvRow().focusRestorer(),
        contentPadding = PaddingValues(start = safe, end = safe + 16.dp, top = 28.dp, bottom = 32.dp),
        horizontalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        items(visible, key = { it.id }) { item ->
            TvChapterCard(item, onClick = { onClick(item.chapter) }, onMenu = { onMenu(item.id) })
        }
        if (chapters.size > CHAPTER_STRIP_SIZE) {
            item(key = "all") {
                TvChapterTile(onClick = onAll) {
                    Row(
                        Modifier.fillMaxSize().padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        val count = pluralStringResource(MR.plurals.manga_num_chapters, chapters.size, chapters.size)
                        Text(
                            "${stringResource(MR.strings.all)} $count",
                            style = MaterialTheme.typography.titleSmall,
                            modifier = Modifier.weight(1f),
                        )
                        Icon(MaterialSymbols.Rounded.ChevronRight, null, tint = TvAccents.Manga)
                    }
                }
            }
        }
    }
}

@Composable
private fun TvChapterTile(
    onClick: () -> Unit,
    onMenu: (() -> Unit)? = null,
    read: Boolean = false,
    content: @Composable () -> Unit,
) {
    Card(
        onClick = onClick,
        onLongClick = onMenu,
        modifier = Modifier.size(244.dp, 118.dp).tvMenuKey(onMenu),
        shape = CardDefaults.shape(RoundedCornerShape(12.dp)),
        colors = CardDefaults.colors(
            containerColor = if (read) Color(0xFF14151C) else Color(0xFF1A1C26),
            focusedContainerColor = Color(0xFF1E212E),
        ),
        scale = CardDefaults.scale(focusedScale = 1.07f),
        border = tvFocusBorder(),
        glow = tvFocusGlow(TvAccents.Manga),
    ) { content() }
}

@Composable
internal fun TvChapterCard(item: ChapterList.Item, onClick: () -> Unit, onMenu: () -> Unit) {
    val chapter = item.chapter
    val muted = Color.White.copy(alpha = 0.58f)
    val started = !chapter.read && chapter.lastPageRead > 0
    val date = remember(chapter.dateUpload) {
        chapter.dateUpload?.let { DateUtils.getRelativeTimeSpanString(it.toEpochMilliseconds()).toString() }
    }
    TvChapterTile(onClick, onMenu, chapter.read) {
        Box(Modifier.fillMaxSize()) {
            Column(
                Modifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = if (chapter.isRecognizedNumber) {
                            stringResource(
                                MR.strings.folder_sync_chapter_short,
                                formatChapterNumber(chapter.chapterNumber),
                            )
                        } else {
                            stringResource(MR.strings.cards_chapter)
                        },
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                        color = if (chapter.read) muted else Color(0xFF64B5F6),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    if (started) {
                        Text(
                            stringResource(MR.strings.chapter_progress, chapter.lastPageRead + 1),
                            style = MaterialTheme.typography.bodySmall,
                            color = Color(0xFF64B5F6),
                        )
                    }
                    if (chapter.bookmark) {
                        Icon(MaterialSymbols.RoundedFilled.Bookmark, null, Modifier.size(18.dp), tint = TvAccents.Manga)
                    }
                    if (item.isDownloaded) {
                        Icon(MaterialSymbols.Rounded.Download, null, Modifier.size(18.dp), tint = Color.White)
                    }
                    if (chapter.read) {
                        Icon(MaterialSymbols.RoundedFilled.CheckCircle, null, Modifier.size(18.dp), tint = muted)
                    }
                }
                Text(
                    chapter.name,
                    style = MaterialTheme.typography.titleSmall,
                    color = if (chapter.read) muted else Color.White,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    listOfNotNull(date, chapter.scanlator?.trim()?.ifEmpty { null }).joinToString("  ·  "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            // Chapters store a page index but no page count, so mark in-progress without guessing a percentage.
            if (started) TvProgressBar(1f, TvAccents.Manga)
        }
    }
}

@Composable
internal fun TvChaptersSidePanel(
    manga: Manga,
    chapters: List<ChapterList>,
    nextChapterId: Long?,
    filterActive: Boolean,
    canDownload: Boolean,
    downloadProgress: (Long) -> Int,
    onFilter: () -> Unit,
    onSort: () -> Unit,
    onChapterClick: (Chapter) -> Unit,
    onMenu: (Long) -> Unit,
    onDismissRequest: () -> Unit,
) {
    val target = remember(chapters, nextChapterId) {
        chapters.indexOfFirst { it is ChapterList.Item && it.id == nextChapterId }.coerceAtLeast(0)
    }
    TvSidePanel(title = stringResource(MR.strings.chapters), onDismissRequest = onDismissRequest) { first ->
        item(key = "chapters") {
            val filter = remember { FocusRequester() }
            val sort = remember { FocusRequester() }
            Column(Modifier.fillParentMaxHeight().tvKeepFocus(first, filter).focusGroup()) {
                Row(Modifier.padding(horizontal = 8.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    TvPanelRow(
                        label = stringResource(MR.strings.action_filter),
                        selected = filterActive,
                        onClick = onFilter,
                        modifier = Modifier.weight(1f).focusRequester(filter).then(
                            if (chapters.isEmpty()) Modifier.focusRequester(first) else Modifier,
                        ),
                        trailing = if (filterActive) MaterialSymbols.Rounded.Check else null,
                    )
                    TvPanelRow(
                        label = stringResource(MR.strings.action_sort),
                        selected = false,
                        onClick = onSort,
                        supporting = TvChapterSortModes.firstOrNull { it.first == manga.sorting }?.let {
                            stringResource(it.second)
                        },
                        modifier = Modifier.weight(1f).focusRequester(sort),
                        trailing = if (manga.sortDescending()) {
                            MaterialSymbols.Rounded.ArrowDownward
                        } else {
                            MaterialSymbols.Rounded.ArrowUpward
                        },
                    )
                }
                Text(
                    stringResource(
                        if (chapters.isEmpty()) MR.strings.no_chapters_error else MR.strings.tvui_manga_menu_hint,
                    ),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
                LazyColumn(
                    state = rememberLazyListState(initialFirstVisibleItemIndex = target),
                    modifier = Modifier.weight(1f).focusProperties {
                        left = filter
                        right = sort
                    },
                    contentPadding = PaddingValues(8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    itemsIndexed(
                        chapters,
                        key = { _, item ->
                            when (item) {
                                is ChapterList.Item -> item.id
                                is ChapterList.MissingCount -> "missing:${item.id}"
                            }
                        },
                    ) { index, item ->
                        when (item) {
                            is ChapterList.Item -> TvChapterRow(
                                item = item,
                                manga = manga,
                                showDownload = canDownload,
                                downloadProgress = { downloadProgress(item.id) },
                                onClick = { onChapterClick(item.chapter) },
                                onMenu = { onMenu(item.id) },
                                modifier = if (index == target) Modifier.focusRequester(first) else Modifier,
                            )
                            is ChapterList.MissingCount -> TvMissingChapters(item.count, Modifier)
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun TvPageBookmarkRow(
    item: MangaExtrasViewModel.Bookmark,
    onClick: () -> Unit,
    onMenu: () -> Unit,
    modifier: Modifier,
    enabled: Boolean = true,
) {
    val bookmark = item.bookmark
    val page = stringResource(MR.strings.page_bookmark_page, bookmark.page + 1)
    ListItem(
        selected = false,
        enabled = enabled,
        onClick = onClick,
        onLongClick = onMenu,
        modifier = modifier.focusProperties { canFocus = enabled }.tvMenuKey(onMenu),
        colors = tvChapterRowColors(1f),
        scale = ListItemDefaults.scale(focusedScale = 1.02f),
        shape = ListItemDefaults.shape(RoundedCornerShape(12.dp)),
        leadingContent = {
            Icon(MaterialSymbols.RoundedFilled.Bookmark, null, tint = TvAccents.Manga, modifier = Modifier.size(20.dp))
        },
        headlineContent = {
            Text(
                bookmark.chapterName,
                style = MaterialTheme.typography.titleSmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
        supportingContent = {
            Text(
                if (bookmark.note.isBlank()) page else "$page · ${bookmark.note}",
                style = MaterialTheme.typography.bodySmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
    )
}

/** What a chapter offers on the phone, by swipe, selection and its download button: Read, marks, downloads. */
@Composable
internal fun TvChapterMenu(
    item: ChapterList.Item,
    canDownload: Boolean,
    onDismissRequest: () -> Unit,
    onPick: (String) -> Unit,
) {
    val chapter = item.chapter
    val inProgress = !chapter.read && chapter.lastPageRead > 0
    TvChoicePanel(
        title = chapter.name,
        choices = buildList {
            add("read" to stringResource(if (inProgress) MR.strings.action_resume else MR.strings.action_start))
            if (!chapter.read) add("mark_read" to stringResource(MR.strings.action_mark_as_read))
            if (chapter.read || inProgress) add("mark_unread" to stringResource(MR.strings.action_mark_as_unread))
            add("prev_read" to stringResource(MR.strings.action_mark_previous_as_read))
            add("prev_unread" to stringResource(MR.strings.action_mark_previous_as_unread))
            add(
                "bookmark" to stringResource(
                    if (chapter.bookmark) MR.strings.action_remove_bookmark else MR.strings.action_bookmark,
                ),
            )
            if (canDownload) {
                val download = ChapterDownloadAction.START.name to stringResource(MR.strings.action_download)
                val now = ChapterDownloadAction.START_NOW.name to
                    stringResource(MR.strings.action_start_downloading_now)
                when (item.downloadState) {
                    Download.State.NOT_DOWNLOADED -> {
                        add(download)
                        add(now)
                    }
                    Download.State.ERROR -> add(download)
                    Download.State.QUEUE, Download.State.DOWNLOADING -> {
                        add(now)
                        add(ChapterDownloadAction.CANCEL.name to stringResource(MR.strings.media_download_cancel))
                    }
                    Download.State.DOWNLOADED -> {
                        add(ChapterDownloadAction.DELETE.name to stringResource(MR.strings.action_delete))
                    }
                }
            }
        },
        current = null,
        onDismissRequest = onDismissRequest,
        onPick = onPick,
    )
}

@Composable
internal fun TvChapterRow(
    item: ChapterList.Item,
    manga: Manga,
    showDownload: Boolean,
    downloadProgress: () -> Int,
    onClick: () -> Unit,
    onMenu: () -> Unit,
    modifier: Modifier,
) {
    val chapter = item.chapter
    val date = relativeDateText(chapter.dateUpload)
    val progress = if (!chapter.read && chapter.lastPageRead > 0) {
        stringResource(MR.strings.chapter_progress, chapter.lastPageRead + 1)
    } else {
        null
    }
    val scanlator = chapter.scanlator?.trim()?.takeIf { it.isNotEmpty() }
    val download = when (item.downloadState.takeIf { showDownload }) {
        Download.State.QUEUE -> stringResource(MR.strings.media_download_queued)
        Download.State.DOWNLOADING -> stringResource(MR.strings.downloading_with_progress, downloadProgress())
        Download.State.ERROR -> stringResource(MR.strings.chapter_error)
        else -> null
    }
    val subtitle = listOfNotNull(date, progress, scanlator, download).joinToString("  ·  ")

    ListItem(
        selected = false,
        onClick = onClick,
        onLongClick = onMenu,
        modifier = modifier.tvMenuKey(onMenu),
        colors = tvChapterRowColors(if (chapter.read) 0.58f else 1f),
        scale = ListItemDefaults.scale(focusedScale = 1.02f),
        shape = ListItemDefaults.shape(RoundedCornerShape(12.dp)),
        leadingContent = {
            Box(Modifier.size(24.dp), contentAlignment = Alignment.Center) {
                when {
                    chapter.bookmark -> Icon(
                        MaterialSymbols.RoundedFilled.Bookmark,
                        contentDescription = null,
                        tint = TvAccents.Manga,
                        modifier = Modifier.size(20.dp),
                    )
                    chapter.read -> Icon(
                        MaterialSymbols.RoundedFilled.CheckCircle,
                        contentDescription = null,
                        modifier = Modifier.size(20.dp),
                    )
                    else -> Box(
                        Modifier
                            .size(9.dp)
                            .clip(CircleShape)
                            .background(TvAccents.Manga),
                    )
                }
            }
        },
        headlineContent = {
            Text(
                text = if (manga.displayMode == Manga.CHAPTER_DISPLAY_NUMBER) {
                    stringResource(MR.strings.display_mode_chapter, formatChapterNumber(chapter.chapterNumber))
                } else {
                    chapter.name
                },
                style = MaterialTheme.typography.titleSmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
        supportingContent = subtitle.takeIf { it.isNotEmpty() }?.let { text ->
            {
                Text(
                    text = text,
                    style = MaterialTheme.typography.bodySmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        },
        trailingContent = if (showDownload && item.downloadState != Download.State.NOT_DOWNLOADED) {
            { TvDownloadState(item.downloadState, downloadProgress) }
        } else {
            null
        },
    )
}

/** The phone's download indicator, without its button: a ring while queued or downloading, a mark when done. */
@Composable
private fun TvDownloadState(state: Download.State, progress: () -> Int) {
    val color = LocalContentColor.current
    when (state) {
        Download.State.QUEUE, Download.State.DOWNLOADING -> Box(Modifier.size(24.dp), Alignment.Center) {
            CombinedCircularProgressIndicator(
                progress = { if (state == Download.State.QUEUE) 0f else progress() / 100f },
                modifier = Modifier.size(22.dp),
            )
            Icon(
                CustomMaterialSymbols.Rounded.DownloadArrow,
                contentDescription = null,
                modifier = Modifier.size(24.dp),
            )
        }
        Download.State.DOWNLOADED -> Icon(
            MaterialSymbols.Rounded.Download,
            contentDescription = stringResource(MR.strings.label_downloaded),
            modifier = Modifier.size(22.dp),
        )
        Download.State.ERROR -> Icon(
            MaterialSymbols.Rounded.Error,
            contentDescription = stringResource(MR.strings.chapter_error),
            tint = MaterialTheme.colorScheme.error,
            modifier = Modifier.size(22.dp),
        )
        Download.State.NOT_DOWNLOADED -> Unit
    }
}

/** The phone's gap between chapters whose numbers skip some. */
@Composable
internal fun TvMissingChapters(count: Int, modifier: Modifier) {
    val line = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f)
    Row(
        modifier = modifier.padding(horizontal = 16.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(Modifier.weight(1f).height(1.dp).background(line))
        Text(
            pluralStringResource(MR.plurals.missing_chapters, count, count),
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Box(Modifier.weight(1f).height(1.dp).background(line))
    }
}

@Composable
private fun tvChapterRowColors(alpha: Float) = ListItemDefaults.colors(
    containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.42f),
    contentColor = MaterialTheme.colorScheme.onSurface.copy(alpha = alpha),
    focusedContainerColor = MaterialTheme.colorScheme.onSurface,
    focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
)
