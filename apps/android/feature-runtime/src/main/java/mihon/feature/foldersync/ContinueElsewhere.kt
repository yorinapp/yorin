package mihon.feature.foldersync

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Sync
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import yorin.sync.PositionHint
import yorin.sync.watchClock

/** `PositionHint.deviceName` when the other device sent no name (the engine's English fallback). */
private const val ANOTHER_DEVICE = "another device"

/**
 * "Continue from page 14 · iPad" on a manga page, when the latest reading position came from another device and
 * folder sync is on. Tapping opens that chapter, which the reader starts at the synced page.
 */
@Composable
fun MangaContinueElsewhere(
    mangaId: Long,
    chapters: List<Chapter>,
    onOpen: (Chapter) -> Unit,
    modifier: Modifier = Modifier,
) {
    val sync = LocalContext.current.appGraph.folderSync
    val state by sync.state.collectAsState()
    val on by sync.preferences.enabled.collectAsState()
    val hint by produceState<PositionHint?>(null, mangaId, chapters, state.syncing, on) {
        value = if (on) runCatching { sync.mangaHint(mangaId) }.getOrNull() else null
    }
    val shown = hint ?: return
    val chapter = chapters.firstOrNull { it.id == shown.chapterOrEpisodeId }
    val device = if (shown.deviceName == ANOTHER_DEVICE) {
        stringResource(MR.strings.folder_sync_another_device)
    } else {
        shown.deviceName
    }
    HintLine(
        text = stringResource(MR.strings.folder_sync_continue_page, shown.position + 1, device),
        onClick = chapter?.let { { onOpen(it) } },
        modifier = modifier,
    )
}

/**
 * "Continue at 12:31 · iPad" on a title page, when the latest watch position came from another device and folder
 * sync is on. [onOpen] gets the episode's `media_episode._id`; the player resumes from the synced position.
 */
@Composable
fun MediaContinueElsewhere(
    mediaId: Long,
    refreshKey: Any?,
    onOpen: (episodeId: Long) -> Unit,
    modifier: Modifier = Modifier,
) {
    val sync = LocalContext.current.appGraph.folderSync
    val state by sync.state.collectAsState()
    val on by sync.preferences.enabled.collectAsState()
    val hint by produceState<PositionHint?>(null, mediaId, refreshKey, state.syncing, on) {
        value = if (on) runCatching { sync.mediaHint(mediaId) }.getOrNull() else null
    }
    val shown = hint ?: return
    val device = if (shown.deviceName == ANOTHER_DEVICE) {
        stringResource(MR.strings.folder_sync_another_device)
    } else {
        shown.deviceName
    }
    HintLine(
        text = stringResource(MR.strings.folder_sync_continue_at, watchClock(shown.position), device),
        onClick = { onOpen(shown.chapterOrEpisodeId) },
        modifier = modifier,
    )
}

/**
 * "Continue on iPad · Ch. 48" on a novel's page, when the latest reading position came from another device and
 * folder sync is on. [onOpen] gets the chapter's `novel_chapter._id`; the reader resumes from the synced locator.
 */
@Composable
fun NovelContinueElsewhere(
    novelId: Long,
    refreshKey: Any?,
    onOpen: (chapterId: Long) -> Unit,
    modifier: Modifier = Modifier,
) {
    val sync = LocalContext.current.appGraph.folderSync
    val state by sync.state.collectAsState()
    val on by sync.preferences.enabled.collectAsState()
    val hint by produceState<PositionHint?>(null, novelId, refreshKey, state.syncing, on) {
        value = if (on) runCatching { sync.novelHint(novelId) }.getOrNull() else null
    }
    val shown = hint ?: return
    val device = if (shown.deviceName == ANOTHER_DEVICE) {
        stringResource(MR.strings.folder_sync_another_device)
    } else {
        shown.deviceName
    }
    val chapter = shown.episodeNumber?.let {
        val number = if (it % 1.0 == 0.0) it.toLong().toString() else it.toString()
        stringResource(MR.strings.folder_sync_chapter_short, number)
    } ?: shown.name
    HintLine(
        text = stringResource(MR.strings.folder_sync_continue_on, device, chapter),
        onClick = { onOpen(shown.chapterOrEpisodeId) },
        modifier = modifier,
    )
}

@Composable
private fun HintLine(text: String, onClick: (() -> Unit)?, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = MaterialSymbols.Rounded.Sync,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.primary,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = text,
            modifier = Modifier.padding(start = 8.dp),
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.Medium,
            color = MaterialTheme.colorScheme.primary,
        )
    }
}
