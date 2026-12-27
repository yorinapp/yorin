package mihon.feature.library

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import kotlinx.coroutines.flow.map
import mihon.feature.shelves.BingeQueueShelf
import mihon.feature.shelves.ShelfCard
import mihon.feature.shelves.ShelfRow
import mihon.feature.shelves.SmartShelfRows
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.DragHandle
import mihon.icons.materialsymbols.rounded.Tune
import sh.calvin.reorderable.ReorderableItem
import sh.calvin.reorderable.rememberReorderableLazyListState
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveReorderHandle
import tachiyomi.presentation.core.components.CheckboxItem
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.SettingsChipRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.util.collectAsState

/** The Library's top rows, in the order picked on [LibrarySectionsScreen]. */
@Composable
fun LibrarySections(
    summary: @Composable () -> Unit,
    onOpenManga: (Long) -> Unit,
    onContinue: (LibraryManga) -> Unit,
    onOpenChapter: (mangaId: Long, chapterId: Long) -> Unit,
    onEditQueue: () -> Unit,
) {
    val viewModel = metroViewModel<LibrarySectionsViewModel>()
    val sections by viewModel.sections.collectAsStateWithLifecycle()
    sections.forEach { section ->
        when (section) {
            LibrarySection.Summary -> summary()
            LibrarySection.ContinueReading -> {
                val items by viewModel.continueReading.collectAsStateWithLifecycle()
                if (items.isNotEmpty()) {
                    ShelfRow(title = stringResource(section.title)) {
                        items(items, key = { it.id }) { item ->
                            ShelfCard(
                                manga = item.manga,
                                caption = stringResource(MR.strings.shelf_unread, item.unreadCount),
                                badge = null,
                            ) { onContinue(item) }
                        }
                    }
                }
            }
            LibrarySection.UpNext -> {
                val entries by viewModel.upNext.collectAsStateWithLifecycle()
                if (entries.isNotEmpty()) {
                    ShelfRow(title = stringResource(section.title)) {
                        items(entries, key = { it.item.id }) { entry ->
                            ShelfCard(
                                manga = entry.item.manga,
                                caption = entry.next.name,
                                badge = "+${entry.newCount}",
                            ) { onOpenChapter(entry.item.id, entry.next.id) }
                        }
                    }
                }
            }
            LibrarySection.Queue -> BingeQueueShelf(onOpenManga = onOpenManga, onEditQueue = onEditQueue)
            LibrarySection.SmartShelves -> SmartShelfRows(onOpenManga = onOpenManga)
        }
    }
}

/** Library sections: which rows show at the top of the Library, reordered by dragging. */
class LibrarySectionsScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<LibrarySectionsViewModel>()
        val storedOrder by viewModel.preferences.sectionOrder.collectAsState()
        val enabled by viewModel.preferences.sectionsEnabled.collectAsState()
        val upNextDays by viewModel.preferences.upNextDays.collectAsState()
        val order = remember(storedOrder) { LibrarySection.parseOrder(storedOrder) }

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.library_sections),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { padding ->
            val listState = rememberLazyListState()
            val items = remember { order.toMutableStateList() }
            fun move(from: Int, to: Int) {
                items.add(to, items.removeAt(from))
                viewModel.move(from, to)
            }
            val reorderableState = rememberReorderableLazyListState(listState, padding) { from, to ->
                // The header item comes first
                move(from.index - 1, to.index - 1)
            }
            LaunchedEffect(order) {
                if (!reorderableState.isAnyItemDragging) {
                    items.clear()
                    items.addAll(order)
                }
            }
            LazyColumn(
                state = listState,
                contentPadding = PaddingValues(bottom = padding.calculateBottomPadding() + 24.dp),
                modifier = Modifier.fillMaxSize().padding(top = padding.calculateTopPadding()),
            ) {
                item { GroupedSectionHeader(stringResource(MR.strings.library_sections_header)) }
                itemsIndexed(items, key = { _, section -> section.name }) { index, section ->
                    ReorderableItem(reorderableState, section.name) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .groupedRow(index, items.size)
                                .padding(start = 4.dp, end = 16.dp, top = 8.dp, bottom = 8.dp),
                        ) {
                            AdaptiveReorderHandle(index, items.size, onMove = ::move) {
                                Icon(
                                    imageVector = MaterialSymbols.Rounded.DragHandle,
                                    contentDescription = null,
                                    modifier = Modifier.draggableHandle().padding(12.dp),
                                )
                            }
                            Column(Modifier.weight(1f)) {
                                Text(stringResource(section.title), style = MaterialTheme.typography.bodyLarge)
                                Text(
                                    stringResource(section.explanation),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            IosSwitch(checked = section.name in enabled, onCheckedChange = {
                                viewModel.toggle(section)
                            })
                        }
                    }
                }
                item { GroupedSectionFooter(stringResource(MR.strings.library_sections_footer)) }
                item {
                    Spacer(Modifier.height(8.dp))
                    GroupedSection(header = stringResource(MR.strings.library_section_up_next)) {
                        val choices = LibraryExtrasPreferences.DAY_CHOICES
                        SegmentedPicker(
                            options = choices.map { pluralStringResource(MR.plurals.day, it, it) },
                            selectedIndex = choices.indexOf(upNextDays).coerceAtLeast(0),
                            onSelect = { viewModel.preferences.upNextDays.set(choices[it]) },
                            modifier = Modifier.padding(12.dp),
                        )
                    }
                    GroupedSectionFooter(stringResource(MR.strings.library_section_up_next_footer))
                }
            }
        }
    }
}

/**
 * Library → Display, near the top like on iOS: opens [LibrarySectionsScreen], summing up the rows shown above the
 * library.
 */
@Composable
fun LibrarySectionsRow(preferences: LibraryExtrasPreferences, onDismissRequest: () -> Unit) {
    val navigator = LocalNavigator.current ?: return
    val order by preferences.sectionOrder.collectAsState()
    val enabled by preferences.sectionsEnabled.collectAsState()
    val shown = LibrarySection.visible(order, enabled)
    val summary = if (shown.isEmpty()) {
        stringResource(MR.strings.off)
    } else {
        shown.map { stringResource(it.title) }.joinToString(", ")
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable {
                onDismissRequest()
                navigator.push(LibrarySectionsScreen())
            }
            .padding(horizontal = 24.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Icon(MaterialSymbols.Rounded.Tune, contentDescription = null)
        Column(Modifier.weight(1f)) {
            Text(stringResource(MR.strings.library_sections), style = MaterialTheme.typography.bodyLarge)
            Text(
                summary,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Icon(
            MaterialSymbols.Rounded.ChevronRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

/** Library → Display: tracker badges and the stalled mark. */
@Composable
fun LibraryExtrasSettings(preferences: LibraryExtrasPreferences, onDismissRequest: () -> Unit) {
    val stalledDays by preferences.stalledDays.collectAsState()
    CheckboxItem(label = stringResource(MR.strings.library_tracker_badges), pref = preferences.trackerBadges)
    SettingsChipRow(MR.strings.library_stalled_after) {
        LibraryExtrasPreferences.STALLED_CHOICES.forEach { days ->
            FilterPill(
                selected = stalledDays == days,
                onClick = { preferences.stalledDays.set(days) },
                label = {
                    Text(
                        if (days == 0) {
                            stringResource(MR.strings.off)
                        } else {
                            pluralStringResource(MR.plurals.day, days, days)
                        },
                    )
                },
            )
        }
    }
}
