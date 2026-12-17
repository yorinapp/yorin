package mihon.feature.media.ui.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.library.components.DownloadsBadge
import eu.kanade.presentation.library.components.LanguageBadge
import eu.kanade.presentation.library.components.MangaComfortableGridItem
import eu.kanade.presentation.library.components.MangaCompactGridItem
import eu.kanade.presentation.library.components.MangaListItem
import eu.kanade.presentation.library.components.UnreadBadge
import mihon.feature.media.seasons.SeasonBadge
import mihon.feature.media.tracking.ui.TrackBadgeDot
import mihon.feature.media.ui.MediaDisplayMode
import mihon.feature.media.ui.MediaProgressBar
import mihon.feature.titles.displayTitle
import mihon.feature.titles.titleKind
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/** The overlay options and lookups a title's badges are drawn from. */
data class MediaLibraryLook(
    val displayMode: MediaDisplayMode,
    val unwatchedBadge: Boolean,
    val downloadBadge: Boolean,
    val languageBadge: Boolean,
    /** Finished downloads per library entry id. */
    val downloads: Map<Long, Int> = emptyMap(),
    /** The language of the installed source per source id. */
    val languages: Map<Long, String> = emptyMap(),
)

/** One title of the Anime or Movies & TV library, in the grid or list kind of [MediaLibraryLook.displayMode]. */
@Composable
internal fun MediaLibraryItem(
    entry: MediaLibraryEntry,
    look: MediaLibraryLook,
    selected: Boolean,
    server: LibraryServer?,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val title = displayTitle(entry.media.title, entry.media.titleKind)
    val cover = entry.media.thumbnailUrl
    val subtitle = entry.seasonBadge?.let { seasonBadgeText(it) }
    val downloaded = if (look.downloadBadge) {
        entry.groupedIds.ifEmpty { listOf(entry.media.id) }.sumOf { look.downloads[it] ?: 0 }
    } else {
        0
    }
    val language = if (look.languageBadge) look.languages[entry.media.sourceId].orEmpty() else ""
    val unwatched = if (look.unwatchedBadge) entry.newEpisodes else 0
    val compact = look.displayMode == MediaDisplayMode.COMPACT_GRID
    val overlay: @Composable androidx.compose.foundation.layout.BoxScope.() -> Unit = {
        server?.let { SourceBadge(it) }
        TrackBadgeDot(entry.trackBadge)
        if (entry.progress > 0f) {
            MediaProgressBar(
                progress = entry.progress,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(horizontal = 6.dp, vertical = if (compact) 2.dp else 6.dp),
            )
        }
    }
    when (look.displayMode) {
        MediaDisplayMode.LIST -> MangaListItem(
            coverData = cover,
            title = title,
            subtitle = subtitle,
            isSelected = selected,
            onClick = onClick,
            onLongClick = onLongClick,
            badge = {
                DownloadsBadge(count = downloaded)
                UnreadBadge(count = unwatched.toLong())
                LanguageBadge(isLocal = false, sourceLanguage = language)
            },
        )
        MediaDisplayMode.COMFORTABLE_GRID -> MangaComfortableGridItem(
            coverData = cover,
            title = title,
            subtitle = subtitle,
            isSelected = selected,
            onClick = onClick,
            onLongClick = onLongClick,
            coverBadgeStart = { DownloadsBadge(count = downloaded) },
            coverBadgeEnd = {
                UnreadBadge(count = unwatched.toLong())
                LanguageBadge(isLocal = false, sourceLanguage = language)
            },
            coverContent = overlay,
        )
        MediaDisplayMode.COMPACT_GRID, MediaDisplayMode.COVER_ONLY_GRID -> MangaCompactGridItem(
            coverData = cover,
            title = title.takeIf { compact },
            subtitle = subtitle.takeIf { compact },
            isSelected = selected,
            onClick = onClick,
            onLongClick = onLongClick,
            coverBadgeStart = { DownloadsBadge(count = downloaded) },
            coverBadgeEnd = {
                UnreadBadge(count = unwatched.toLong())
                LanguageBadge(isLocal = false, sourceLanguage = language)
            },
            coverContent = overlay,
        )
    }
}

/** A franchise card's line: "Continue S2 · E5", "Start S2", "S2 · Watched". */
@Composable
internal fun seasonBadgeText(badge: SeasonBadge): String = when (badge.kind) {
    SeasonBadge.Kind.CONTINUE -> stringResource(MR.strings.media_season_badge_continue, badge.label, badge.nextEpisode)
    SeasonBadge.Kind.START -> stringResource(MR.strings.media_season_badge_start, badge.label)
    SeasonBadge.Kind.WATCHED -> stringResource(MR.strings.media_season_badge_watched, badge.label)
}

/** The category's name and size above the grid when the category tabs are hidden; swiping the grid changes category. */
@Composable
internal fun MediaCategoryTitle(name: String, count: Int?) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(name, style = MaterialTheme.typography.titleMedium, maxLines = 1)
        if (count != null) {
            Text(
                count.toString(),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
