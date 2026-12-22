package eu.kanade.presentation.updates

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.relativeDateText
import eu.kanade.presentation.manga.components.ChapterDownloadAction
import eu.kanade.presentation.manga.components.ChapterDownloadIndicator
import eu.kanade.presentation.manga.components.DotSeparatorText
import eu.kanade.presentation.manga.components.MangaCover
import eu.kanade.presentation.util.relativeTimeSpanString
import eu.kanade.tachiyomi.data.download.model.Download
import eu.kanade.tachiyomi.ui.updates.UpdatesGroup
import eu.kanade.tachiyomi.ui.updates.UpdatesItem
import mihon.feature.titles.TitleKind
import mihon.feature.titles.displayTitle
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.Circle
import tachiyomi.domain.updates.model.UpdatesWithRelations
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.ListGroupHeader
import tachiyomi.presentation.core.components.material.DISABLED_ALPHA
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.selectedBackground

internal fun LazyListScope.updatesLastUpdatedItem(
    lastUpdated: Long,
) {
    item(key = "updates-lastUpdated") {
        UpdatesLastUpdatedHeader(
            lastUpdated = lastUpdated,
            modifier = Modifier.animateItem(fadeInSpec = null, fadeOutSpec = null),
        )
    }
}

@Composable
internal fun UpdatesLastUpdatedHeader(
    lastUpdated: Long,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .padding(horizontal = MaterialTheme.padding.medium, vertical = MaterialTheme.padding.small),
    ) {
        Text(
            text = stringResource(MR.strings.updates_last_update_info, relativeTimeSpanString(lastUpdated)),
            fontStyle = FontStyle.Italic,
        )
    }
}

/** What a folded row shows of its extra chapters: the first and last five around "and N more", as iOS. */
private const val MAX_EXTRA = 10

private sealed interface UpdatesRow {
    val key: String

    data class Header(val model: UpdatesUiModel.Header) : UpdatesRow {
        override val key = "updatesHeader-${model.hashCode()}"
    }

    data class Group(val group: UpdatesGroup, val expanded: Boolean) : UpdatesRow {
        override val key = "updates-${group.head.update.mangaId}-${group.head.update.chapterId}"
    }

    data class Sub(val item: UpdatesItem) : UpdatesRow {
        override val key = "updates-${item.update.mangaId}-${item.update.chapterId}"
    }

    data class More(val groupKey: String, val count: Int) : UpdatesRow {
        override val key = "updatesMore-$groupKey"
    }
}

private fun flattenRows(
    uiModels: List<UpdatesUiModel>,
    toggledGroups: Set<String>,
    collapseGrouped: Boolean,
): List<UpdatesRow> {
    return uiModels.flatMap<UpdatesUiModel, UpdatesRow> { model ->
        when (model) {
            is UpdatesUiModel.Header -> listOf<UpdatesRow>(UpdatesRow.Header(model))
            is UpdatesUiModel.Item -> {
                val group = model.group
                val expanded = (group.key in toggledGroups) == collapseGrouped
                buildList<UpdatesRow> {
                    add(UpdatesRow.Group(group, expanded))
                    if (expanded) {
                        val extra = group.extra
                        if (extra.size > MAX_EXTRA + 1) {
                            extra.take(MAX_EXTRA / 2).forEach { add(UpdatesRow.Sub(it)) }
                            add(UpdatesRow.More(group.key, extra.size - MAX_EXTRA))
                            extra.takeLast(MAX_EXTRA / 2).forEach { add(UpdatesRow.Sub(it)) }
                        } else {
                            extra.forEach { add(UpdatesRow.Sub(it)) }
                        }
                    }
                }
            }
        }
    }
}

internal fun LazyListScope.updatesUiItems(
    uiModels: List<UpdatesUiModel>,
    selectionMode: Boolean,
    collapseGrouped: Boolean,
    toggledGroups: Set<String>,
    onToggleGroup: (String) -> Unit,
    onUpdateSelected: (UpdatesItem, Boolean, Boolean) -> Unit,
    onUpdateGroupSelected: (UpdatesGroup, Boolean) -> Unit,
    onClickCover: (UpdatesItem) -> Unit,
    onClickUpdate: (UpdatesItem) -> Unit,
    onDownloadChapter: (List<UpdatesItem>, ChapterDownloadAction) -> Unit,
) {
    items(
        items = flattenRows(uiModels, toggledGroups, collapseGrouped),
        contentType = {
            when (it) {
                is UpdatesRow.Header -> "header"
                is UpdatesRow.Group -> "item"
                is UpdatesRow.Sub -> "sub"
                is UpdatesRow.More -> "more"
            }
        },
        key = { it.key },
    ) { row ->
        when (row) {
            is UpdatesRow.Header -> {
                ListGroupHeader(
                    modifier = Modifier.animateItem(),
                    text = relativeDateText(row.model.date),
                )
            }
            is UpdatesRow.Group -> {
                val group = row.group
                val updatesItem = group.head
                val folded = group.extra.isNotEmpty()
                val selected = group.all.all { it.selected }
                UpdatesUiItem(
                    modifier = Modifier.animateItem(),
                    update = updatesItem.update,
                    selected = selected,
                    readProgress = updatesItem.update.lastPageRead
                        .takeIf { !updatesItem.update.read && it > 0L }
                        ?.let { stringResource(MR.strings.chapter_progress, it + 1) },
                    foldedCount = if (folded && !row.expanded) group.extra.size else 0,
                    onToggleFold = { onToggleGroup(group.key) }.takeIf { folded && !selectionMode },
                    expanded = row.expanded,
                    onLongClick = {
                        if (folded) {
                            onUpdateGroupSelected(group, !selected)
                        } else {
                            onUpdateSelected(updatesItem, !updatesItem.selected, true)
                        }
                    },
                    onClick = {
                        when {
                            selectionMode && folded -> onUpdateGroupSelected(group, !selected)
                            selectionMode -> onUpdateSelected(updatesItem, !updatesItem.selected, false)
                            else -> onClickUpdate(updatesItem)
                        }
                    },
                    onClickCover = { onClickCover(updatesItem) }.takeIf { !selectionMode },
                    onDownloadChapter = { action: ChapterDownloadAction ->
                        onDownloadChapter(listOf(updatesItem), action)
                    }.takeIf { !selectionMode },
                    downloadStateProvider = updatesItem.downloadStateProvider,
                    downloadProgressProvider = updatesItem.downloadProgressProvider,
                )
            }
            is UpdatesRow.Sub -> {
                val updatesItem = row.item
                UpdatesSubRow(
                    modifier = Modifier.animateItem(),
                    item = updatesItem,
                    onLongClick = { onUpdateSelected(updatesItem, !updatesItem.selected, true) },
                    onClick = {
                        if (selectionMode) {
                            onUpdateSelected(updatesItem, !updatesItem.selected, false)
                        } else {
                            onClickUpdate(updatesItem)
                        }
                    },
                    onDownloadChapter = { action: ChapterDownloadAction ->
                        onDownloadChapter(listOf(updatesItem), action)
                    }.takeIf { !selectionMode },
                )
            }
            is UpdatesRow.More -> {
                Text(
                    text = stringResource(MR.strings.updates_and_more, row.count),
                    style = MaterialTheme.typography.bodySmall,
                    color = LocalContentColor.current.copy(alpha = DISABLED_ALPHA),
                    modifier = Modifier
                        .animateItem()
                        .padding(start = SUB_ROW_INDENT, top = 6.dp, bottom = 6.dp),
                )
            }
        }
    }
}

private val SUB_ROW_INDENT = 76.dp

/** A chapter folded under its manga's row: smaller, indented under the title, with its own download state. */
@Composable
private fun UpdatesSubRow(
    item: UpdatesItem,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    onDownloadChapter: ((ChapterDownloadAction) -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val haptic = LocalHapticFeedback.current
    val update = item.update
    val textAlpha = if (update.read) READ_ALPHA else 1f
    Row(
        modifier = modifier
            .selectedBackground(item.selected)
            .combinedClickable(
                onClick = onClick,
                onLongClick = {
                    onLongClick()
                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                },
            )
            .padding(start = SUB_ROW_INDENT, end = MaterialTheme.padding.medium, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (update.bookmark) {
                    Icon(
                        imageVector = MaterialSymbols.RoundedFilled.Bookmark,
                        contentDescription = stringResource(MR.strings.action_filter_bookmarked),
                        modifier = Modifier.height(14.dp),
                        tint = MaterialTheme.colorScheme.primary,
                    )
                    Spacer(modifier = Modifier.width(2.dp))
                }
                Text(
                    text = update.chapterName,
                    maxLines = 1,
                    style = MaterialTheme.typography.bodySmall,
                    color = LocalContentColor.current.copy(alpha = textAlpha),
                    overflow = TextOverflow.Ellipsis,
                )
            }
            update.scanlator?.takeIf { it.isNotBlank() }?.let {
                Text(
                    text = it,
                    maxLines = 1,
                    style = MaterialTheme.typography.labelSmall,
                    color = LocalContentColor.current.copy(alpha = DISABLED_ALPHA),
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        ChapterDownloadIndicator(
            enabled = onDownloadChapter != null,
            modifier = Modifier.padding(start = 4.dp),
            downloadStateProvider = item.downloadStateProvider,
            downloadProgressProvider = item.downloadProgressProvider,
            onClick = { onDownloadChapter?.invoke(it) },
        )
    }
}

/** Row height and read dimming of the iOS Recents rows: a 48 x 68 cover with two lines beside it. */
private val RecentRowHeight = 84.dp
private const val READ_ALPHA = 0.45f

@Composable
private fun UpdatesUiItem(
    update: UpdatesWithRelations,
    selected: Boolean,
    readProgress: String?,
    foldedCount: Int,
    expanded: Boolean,
    onToggleFold: (() -> Unit)?,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    onClickCover: (() -> Unit)?,
    onDownloadChapter: ((ChapterDownloadAction) -> Unit)?,
    // Download Indicator
    downloadStateProvider: () -> Download.State,
    downloadProgressProvider: () -> Int,
    modifier: Modifier = Modifier,
) {
    val haptic = LocalHapticFeedback.current
    val textAlpha = if (update.read) READ_ALPHA else 1f

    Row(
        modifier = modifier
            .selectedBackground(selected)
            .combinedClickable(
                onClick = onClick,
                onLongClick = {
                    onLongClick()
                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                },
            )
            .height(RecentRowHeight)
            .padding(horizontal = MaterialTheme.padding.medium),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MangaCover.Book(
            modifier = Modifier
                .padding(vertical = 8.dp)
                .fillMaxHeight(),
            shape = RoundedCornerShape(6.dp),
            data = update.coverData,
            onClick = onClickCover,
        )

        Column(
            modifier = Modifier
                .padding(horizontal = 12.dp)
                .weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = displayTitle(update.mangaTitle, TitleKind.MANGA),
                maxLines = 1,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                color = LocalContentColor.current.copy(alpha = textAlpha),
                overflow = TextOverflow.Ellipsis,
            )

            Row(verticalAlignment = Alignment.CenterVertically) {
                var textHeight by remember { mutableIntStateOf(0) }
                if (!update.read) {
                    Icon(
                        imageVector = MaterialSymbols.RoundedFilled.Circle,
                        contentDescription = stringResource(MR.strings.unread),
                        modifier = Modifier
                            .height(8.dp)
                            .padding(end = 4.dp),
                        tint = MaterialTheme.colorScheme.primary,
                    )
                }
                if (update.bookmark) {
                    Icon(
                        imageVector = MaterialSymbols.RoundedFilled.Bookmark,
                        contentDescription = stringResource(MR.strings.action_filter_bookmarked),
                        modifier = Modifier
                            .sizeIn(maxHeight = with(LocalDensity.current) { textHeight.toDp() - 2.dp }),
                        tint = MaterialTheme.colorScheme.primary,
                    )
                    Spacer(modifier = Modifier.width(2.dp))
                }
                Text(
                    text = update.chapterName,
                    maxLines = 1,
                    style = MaterialTheme.typography.bodyMedium,
                    color = LocalContentColor.current.copy(alpha = textAlpha),
                    overflow = TextOverflow.Ellipsis,
                    onTextLayout = { textHeight = it.size.height },
                    modifier = Modifier
                        .weight(weight = 1f, fill = false),
                )
                if (readProgress != null) {
                    DotSeparatorText()
                    Text(
                        text = readProgress,
                        maxLines = 1,
                        color = LocalContentColor.current.copy(alpha = DISABLED_ALPHA),
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            if (foldedCount > 0) {
                Text(
                    text = stringResource(MR.strings.updates_and_more, foldedCount),
                    maxLines = 1,
                    style = MaterialTheme.typography.bodySmall,
                    color = LocalContentColor.current.copy(alpha = DISABLED_ALPHA),
                )
            }
        }

        ChapterDownloadIndicator(
            enabled = onDownloadChapter != null,
            modifier = Modifier.padding(start = 4.dp),
            downloadStateProvider = downloadStateProvider,
            downloadProgressProvider = downloadProgressProvider,
            onClick = { onDownloadChapter?.invoke(it) },
        )
        if (onToggleFold != null) {
            IconButton(onClick = onToggleFold) {
                Icon(
                    imageVector = MaterialSymbols.Rounded.KeyboardArrowDown,
                    contentDescription = stringResource(
                        if (expanded) MR.strings.updates_show_fewer_chapters else MR.strings.updates_show_more_chapters,
                    ),
                    modifier = Modifier.rotate(if (expanded) 180f else 0f),
                )
            }
        }
    }
}
