package eu.kanade.presentation.manga.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.Sort
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.FilterList
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.SECONDARY_ALPHA
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.card

/**
 * The count of the chapter card and, on the right as on iOS, two round buttons: the sort menu and the sort and
 * filter sheet (filled with the accent while a filter is on).
 */
@Composable
fun ChapterHeader(
    enabled: Boolean,
    chapterCount: Int?,
    missingChapterCount: Int,
    filterActive: Boolean,
    sortingMode: Long,
    sortDescending: Boolean,
    onSortMode: (Long) -> Unit,
    onFilterClick: () -> Unit,
    summary: String? = null,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 20.dp, end = 16.dp, top = 16.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(MaterialTheme.padding.extraSmall),
        ) {
            Text(
                text = if (chapterCount == null) {
                    stringResource(MR.strings.chapters)
                } else {
                    pluralStringResource(MR.plurals.manga_num_chapters, count = chapterCount, chapterCount)
                },
                // iOS: the chapter count as a title 3 bold section heading.
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                color = MaterialTheme.colorScheme.onBackground,
            )

            if (summary != null) {
                Text(
                    text = summary,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            MissingChaptersWarning(missingChapterCount)
        }

        SortButton(
            enabled = enabled,
            sortingMode = sortingMode,
            sortDescending = sortDescending,
            onSortMode = onSortMode,
        )
        CircleButton(
            enabled = enabled,
            active = filterActive,
            onClick = onFilterClick,
            icon = MaterialSymbols.Rounded.FilterList,
            description = stringResource(MR.strings.chapters_sort_filter),
        )
    }
}

@Composable
private fun SortButton(
    enabled: Boolean,
    sortingMode: Long,
    sortDescending: Boolean,
    onSortMode: (Long) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    Box {
        CircleButton(
            enabled = enabled,
            active = false,
            onClick = { open = true },
            icon = MaterialSymbols.AutoMirroredRounded.Sort,
            description = stringResource(MR.strings.chapters_sort),
        )
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            listOf(
                MR.strings.sort_by_source to Manga.CHAPTER_SORTING_SOURCE,
                MR.strings.sort_by_number to Manga.CHAPTER_SORTING_NUMBER,
                MR.strings.sort_by_upload_date to Manga.CHAPTER_SORTING_UPLOAD_DATE,
                MR.strings.action_sort_alpha to Manga.CHAPTER_SORTING_ALPHABET,
            ).forEach { (label, mode) ->
                DropdownMenuItem(
                    text = { Text(stringResource(label)) },
                    onClick = {
                        onSortMode(mode)
                        open = false
                    },
                    trailingIcon = if (sortingMode == mode) {
                        {
                            Icon(
                                imageVector = if (sortDescending) {
                                    MaterialSymbols.Rounded.ArrowDownward
                                } else {
                                    MaterialSymbols.Rounded.ArrowUpward
                                },
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                        }
                    } else {
                        null
                    },
                )
            }
        }
    }
}

/** iOS's 32pt circle icon button: the card colour, or the accent while [active]. */
@Composable
private fun CircleButton(
    enabled: Boolean,
    active: Boolean,
    onClick: () -> Unit,
    icon: ImageVector,
    description: String,
) {
    val tint = if (active) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.primary
    Box(
        modifier = Modifier
            .size(32.dp)
            .clip(CircleShape)
            .background(if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.card)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(imageVector = icon, contentDescription = description, tint = tint, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun MissingChaptersWarning(count: Int) {
    if (count == 0) {
        return
    }

    Text(
        text = pluralStringResource(MR.plurals.missing_chapters, count = count, count),
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.error.copy(alpha = SECONDARY_ALPHA),
    )
}
