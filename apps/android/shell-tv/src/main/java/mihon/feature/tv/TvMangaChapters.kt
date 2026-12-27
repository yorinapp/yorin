package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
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
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.CheckCircle
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey

@Composable
internal fun TvPageBookmarkRow(
    item: MangaExtrasViewModel.Bookmark,
    onClick: () -> Unit,
    onMenu: () -> Unit,
    modifier: Modifier,
) {
    val bookmark = item.bookmark
    val page = stringResource(MR.strings.page_bookmark_page, bookmark.page + 1)
    ListItem(
        selected = false,
        onClick = onClick,
        onLongClick = onMenu,
        modifier = modifier.tvMenuKey(onMenu),
        colors = tvChapterRowColors(1f),
        shape = ListItemDefaults.shape(RoundedCornerShape(10.dp)),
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
        shape = ListItemDefaults.shape(RoundedCornerShape(10.dp)),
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
            val value = progress()
            if (state == Download.State.QUEUE || value == 0) {
                CircularProgressIndicator(Modifier.size(22.dp), color = color, strokeWidth = 2.dp)
            } else {
                CircularProgressIndicator(
                    progress = { value / 100f },
                    modifier = Modifier.size(22.dp),
                    color = color,
                    strokeWidth = 2.dp,
                    trackColor = color.copy(alpha = 0.25f),
                )
            }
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
