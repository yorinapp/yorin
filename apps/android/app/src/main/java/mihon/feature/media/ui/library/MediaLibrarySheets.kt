package mihon.feature.media.ui.library

import android.content.res.Configuration
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TriStateCheckbox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.AdaptiveSheet
import eu.kanade.presentation.components.TabbedDialog
import eu.kanade.presentation.components.TabbedDialogPaddings
import mihon.feature.library.CategoryLayout
import mihon.feature.media.ui.MediaDisplayMode
import mihon.feature.media.ui.MediaLibraryDisplayPrefs
import mihon.feature.media.ui.MediaLibrarySort
import mihon.feature.media.ui.MediaMode
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Edit
import shiori.domain.media.model.MediaCategory
import tachiyomi.core.common.preference.toggle
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.CheckboxItem
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.HeadingItem
import tachiyomi.presentation.core.components.IosOptionGroup
import tachiyomi.presentation.core.components.IosTextField
import tachiyomi.presentation.core.components.SettingsChipRow
import tachiyomi.presentation.core.components.SliderItem
import tachiyomi.presentation.core.components.SortItem
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.util.collectAsState

/**
 * Set categories on the selected titles: a category every title has is checked, one only some have shows a dash and
 * stays as each title had it unless tapped. Applied when the sheet closes.
 */
@Composable
fun MediaCategorySheet(
    entries: List<MediaLibraryEntry>,
    categories: List<MediaCategory>,
    onDismissRequest: () -> Unit,
    onApply: (checked: Set<Long>, unchecked: Set<Long>) -> Unit,
    onAddCategory: (String) -> Unit,
    onEditCategories: () -> Unit,
) {
    val initial = remember(entries, categories) {
        categories.associate { category ->
            val count = entries.count { category.id in it.categoryIds }
            category.id to when (count) {
                0 -> ToggleableState.Off
                entries.size -> ToggleableState.On
                else -> ToggleableState.Indeterminate
            }
        }
    }
    var states by remember(initial) { mutableStateOf(initial) }
    var adding by remember { mutableStateOf(false) }
    val close = {
        val changed = states.filter { (id, state) -> initial[id] != state }
        if (changed.isNotEmpty()) {
            onApply(
                changed.filterValues { it == ToggleableState.On }.keys,
                changed.filterValues { it == ToggleableState.Off }.keys,
            )
        }
        onDismissRequest()
    }
    AdaptiveSheet(onDismissRequest = close) {
        Column(
            Modifier
                .verticalScroll(rememberScrollState())
                .padding(vertical = 16.dp),
        ) {
            Text(
                text =
                entries.singleOrNull()?.media?.title
                    ?: stringResource(MR.strings.media_selection_count, entries.size),
                style = MaterialTheme.typography.titleLarge,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
            )
            GroupedSection(header = stringResource(MR.strings.action_move_category)) {
                categories.sortedBy { it.order }.forEachIndexed { index, category ->
                    if (index > 0) GroupedDivider()
                    val state = states[category.id] ?: ToggleableState.Off
                    GroupedRow(
                        title = category.name,
                        chevron = false,
                        trailing = { TriStateCheckbox(state = state, onClick = null) },
                        onClick = {
                            val next = if (state == ToggleableState.On) ToggleableState.Off else ToggleableState.On
                            states = states + (category.id to next)
                        },
                    )
                }
                if (categories.isNotEmpty()) GroupedDivider()
                GroupedRow(
                    title = stringResource(MR.strings.media_new_category),
                    icon = MaterialSymbols.Rounded.Add,
                    chevron = false,
                    onClick = { adding = true },
                )
            }
            GroupedSection {
                GroupedRow(
                    title = stringResource(MR.strings.action_edit_categories),
                    icon = MaterialSymbols.Rounded.Edit,
                    onClick = {
                        close()
                        onEditCategories()
                    },
                )
            }
        }
    }
    if (adding) {
        TextInputDialog(
            title = stringResource(MR.strings.media_new_category),
            onDismissRequest = { adding = false },
            onConfirm = {
                onAddCategory(it)
                adding = false
            },
        )
    }
}

/**
 * Library display of Anime or Movies & TV, laid out like the manga library's sheet: Sort and Display tabs, each mode
 * with its own values. Editing categories lives here too.
 */
@Composable
fun MediaLibraryDisplaySheet(
    mode: MediaMode,
    display: MediaLibraryDisplayPrefs,
    onEditCategories: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    val tabTitles = listOf(
        stringResource(MR.strings.action_sort),
        stringResource(MR.strings.action_display),
    )
    TabbedDialog(
        onDismissRequest = onDismissRequest,
        tabTitles = tabTitles,
        pagerState = rememberPagerState(0) { tabTitles.size },
    ) { page ->
        Column(
            modifier = Modifier
                .padding(vertical = TabbedDialogPaddings.Vertical)
                .verticalScroll(rememberScrollState()),
        ) {
            when (page) {
                0 -> SortPage(display)
                1 -> DisplayPage(mode, display, onEditCategories, onDismissRequest)
            }
        }
    }
}

private val sortOptions = listOf(
    MediaLibrarySort.TITLE to MR.strings.media_library_sort_title,
    MediaLibrarySort.LAST_WATCHED to MR.strings.media_library_sort_last_watched,
    MediaLibrarySort.DATE_ADDED to MR.strings.media_library_sort_date_added,
    MediaLibrarySort.NEW_EPISODES to MR.strings.media_library_sort_new_episodes,
    MediaLibrarySort.UNWATCHED_EPISODES to MR.strings.media_library_sort_unwatched,
)

@Composable
private fun SortPage(display: MediaLibraryDisplayPrefs) {
    val sort by display.sort.collectAsState()
    val descending by display.descending.collectAsState()
    HeadingItem(MR.strings.action_sort)
    IosOptionGroup {
        sortOptions.forEach { (option, label) ->
            SortItem(
                label = stringResource(label),
                // Titles run A to Z, every other order puts the most first, so that is the arrow shown by default.
                sortDescending = if (sort == option) {
                    if (option == MediaLibrarySort.TITLE) descending else !descending
                } else {
                    null
                },
                onClick = {
                    if (sort == option) {
                        display.descending.set(!descending)
                    } else {
                        display.sort.set(option)
                    }
                },
            )
        }
    }
    HeadingItem(MR.strings.label_library)
    IosOptionGroup {
        CheckboxItem(
            label = stringResource(MR.strings.media_library_continue_row),
            subtitle = stringResource(MR.strings.media_library_continue_row_summary),
            checked = display.showContinue.collectAsState().value,
            onClick = { display.showContinue.toggle() },
        )
    }
    DisplayFooter(stringResource(MR.strings.media_library_sort_footer))
}

@Composable
private fun DisplayPage(
    mode: MediaMode,
    display: MediaLibraryDisplayPrefs,
    onEditCategories: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    val displayMode by display.displayMode.collectAsState()
    SettingsChipRow(MR.strings.action_display_mode) {
        MediaDisplayMode.entries.forEach { entry ->
            FilterPill(
                selected = displayMode == entry,
                onClick = { display.displayMode.set(entry) },
                label = { Text(stringResource(entry.title)) },
            )
        }
    }
    if (displayMode != MediaDisplayMode.LIST) {
        val configuration = LocalConfiguration.current
        val columnPreference = remember(display) {
            if (configuration.orientation == Configuration.ORIENTATION_LANDSCAPE) {
                display.landscapeColumns
            } else {
                display.portraitColumns
            }
        }
        val columns by columnPreference.collectAsState()
        SliderItem(
            value = columns,
            valueRange = 0..10,
            label = stringResource(MR.strings.pref_library_columns),
            valueString = if (columns > 0) columns.toString() else stringResource(MR.strings.label_auto),
            onChange = columnPreference::set,
            pillColor = MaterialTheme.colorScheme.surfaceContainerHighest,
        )
    }

    val layout by display.categoryLayout.collectAsState()
    HeadingItem(MR.strings.categories)
    SettingsChipRow(MR.strings.library_category_layout) {
        listOf(CategoryLayout.Tabs, CategoryLayout.Sections).forEach { entry ->
            FilterPill(
                selected = layout == entry,
                onClick = { display.categoryLayout.set(entry) },
                label = { Text(stringResource(entry.title)) },
            )
        }
    }
    IosOptionGroup {
        CheckboxItem(label = stringResource(MR.strings.action_display_show_tabs), pref = display.showTabs)
        CheckboxItem(
            label = stringResource(MR.strings.action_display_show_number_of_items),
            pref = display.showNumberOfItems,
        )
        if (mode == MediaMode.ANIME) {
            CheckboxItem(
                label = stringResource(MR.strings.media_library_group_seasons),
                subtitle = stringResource(MR.strings.media_library_group_seasons_footer),
                checked = display.groupSeasons.collectAsState().value,
                onClick = { display.groupSeasons.toggle() },
            )
        }
    }
    TextButton(
        onClick = {
            onDismissRequest()
            onEditCategories()
        },
        modifier = Modifier.padding(horizontal = 12.dp),
    ) { Text(stringResource(MR.strings.action_edit_categories)) }

    HeadingItem(MR.strings.overlay_header)
    IosOptionGroup {
        CheckboxItem(label = stringResource(MR.strings.media_library_badge_unwatched), pref = display.unwatchedBadge)
        CheckboxItem(label = stringResource(MR.strings.media_library_badge_downloaded), pref = display.downloadBadge)
        CheckboxItem(label = stringResource(MR.strings.action_display_language_badge), pref = display.languageBadge)
    }
    DisplayFooter(
        stringResource(
            if (mode == MediaMode.ANIME) {
                MR.strings.media_library_display_footer_anime
            } else {
                MR.strings.media_library_display_footer_tv
            },
        ),
    )
}

@Composable
private fun DisplayFooter(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
    )
}

/** A one-field dialog. */
@Composable
fun TextInputDialog(
    title: String,
    onDismissRequest: () -> Unit,
    onConfirm: (String) -> Unit,
    placeholder: String? = null,
    initial: String = "",
) {
    var text by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismissRequest,
        title = { Text(title) },
        text = {
            IosTextField(
                value = text,
                onValueChange = { text = it },
                singleLine = true,
                placeholder = placeholder?.let { { Text(it) } },
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            TextButton(enabled = text.isNotBlank(), onClick = { onConfirm(text.trim()) }) {
                Text(stringResource(MR.strings.action_ok))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismissRequest) { Text(stringResource(MR.strings.action_cancel)) }
        },
    )
}
