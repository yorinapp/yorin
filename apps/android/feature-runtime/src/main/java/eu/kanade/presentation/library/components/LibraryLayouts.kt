package eu.kanade.presentation.library.components

import androidx.compose.animation.core.AnimationState
import androidx.compose.animation.core.animateDecay
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.category.visualName
import eu.kanade.tachiyomi.ui.library.LibraryItem
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import tachiyomi.domain.category.model.Category
import tachiyomi.domain.library.model.LibraryDisplayMode
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.library.model.LibrarySort
import tachiyomi.domain.library.model.sort
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.readableAccent
import kotlin.math.roundToInt

/** How far the header of [CollapsingHeader] has scrolled away: 0 shows all of it. */
@Stable
internal class CollapsingHeaderState {
    var offset by mutableFloatStateOf(0f)
        private set

    // Read only by the scroll callbacks, so it isn't snapshot state that would relayout on every write
    internal var headerHeight = 0

    /** Moves the header by [delta] (positive shows more) and returns the part used. */
    fun scrollBy(delta: Float): Float {
        val old = offset
        offset = (offset - delta).coerceIn(0f, headerHeight.toFloat())
        return old - offset
    }

    val connection = object : NestedScrollConnection {
        // The header goes away before the content scrolls, and comes back once the content is at its top
        override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset =
            if (available.y < 0) Offset(0f, scrollBy(available.y)) else Offset.Zero

        override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset =
            if (available.y > 0) Offset(0f, scrollBy(available.y)) else Offset.Zero
    }
}

/**
 * [header] scrolls away above [pinned], which then stays at the top over [content]. Every vertical scroll inside
 * [content] (each pager page's own grid) moves the header first, so pages share one header.
 */
@Composable
internal fun CollapsingHeader(
    header: (@Composable () -> Unit)?,
    pinned: (@Composable () -> Unit)?,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val state = remember { CollapsingHeaderState() }
    Layout(
        contents = listOf(
            {
                if (header != null) {
                    Box(
                        Modifier.draggable(
                            orientation = Orientation.Vertical,
                            state = rememberDraggableState { state.scrollBy(it) },
                            // Keep the swipe's momentum so the header glides away or back like a list does
                            onDragStopped = { velocity ->
                                var last = 0f
                                AnimationState(initialValue = 0f, initialVelocity = velocity)
                                    .animateDecay(exponentialDecay()) {
                                        state.scrollBy(value - last)
                                        last = value
                                    }
                            },
                        ),
                    ) { header() }
                }
            },
            { if (pinned != null) pinned() },
            content,
        ),
        modifier = modifier
            .clipToBounds()
            .nestedScroll(state.connection),
    ) { (headerMeasurables, pinnedMeasurables, contentMeasurables), constraints ->
        val loose = constraints.copy(minHeight = 0, maxHeight = Constraints.Infinity)
        val headerPlaceables = headerMeasurables.map { it.measure(loose) }
        val pinnedPlaceables = pinnedMeasurables.map { it.measure(loose) }
        val headerHeight = headerPlaceables.sumOf { it.height }
        val pinnedHeight = pinnedPlaceables.sumOf { it.height }
        state.headerHeight = headerHeight
        val offset = state.offset.roundToInt().coerceIn(0, headerHeight)
        val top = headerHeight - offset + pinnedHeight
        // A fixed height (as if the header were gone) that only slides with the header: measuring the grids to a new
        // height on every scroll delta made them fight the drag, so scrolling felt stuck and flings died.
        val contentHeight = (constraints.maxHeight - pinnedHeight).coerceAtLeast(0)
        val contentPlaceables = contentMeasurables.map {
            it.measure(constraints.copy(minHeight = contentHeight, maxHeight = contentHeight))
        }
        layout(constraints.maxWidth, constraints.maxHeight) {
            var y = -offset
            headerPlaceables.forEach {
                it.place(0, y)
                y += it.height
            }
            pinnedPlaceables.forEach {
                it.place(0, y)
                y += it.height
            }
            contentPlaceables.forEach { it.place(0, top) }
        }
    }
}

/** The Title only layout's pinned header: the category, its series count and the sort pill. */
@Composable
internal fun LibraryTitleHeader(
    category: Category,
    count: Int,
    onClickSort: () -> Unit,
) {
    LibraryCategoryHeader(
        title = category.visualName,
        count = count,
        collapsed = false,
        collapsible = false,
        sort = category.sort,
        onClick = {},
        onClickSort = onClickSort,
    )
}

/** The Sections layout: every category one after another, each folding up from its header. */
@Composable
internal fun LibrarySectionsLayout(
    categories: List<Category>,
    contentPadding: PaddingValues,
    displayMode: LibraryDisplayMode,
    columns: Int,
    selection: Set<Long>,
    searchQuery: String?,
    collapsed: Set<Long>,
    onToggleSection: (Category) -> Unit,
    onClickSort: (Category) -> Unit,
    onGlobalSearchClicked: () -> Unit,
    getItemsForCategory: (Category) -> List<LibraryItem>,
    onClickManga: (Category, LibraryManga) -> Unit,
    onLongClickManga: (Category, LibraryManga) -> Unit,
    onClickContinueReading: ((LibraryManga) -> Unit)?,
    header: (@Composable () -> Unit)?,
) {
    val searching = !searchQuery.isNullOrEmpty()
    LazyLibraryGrid(
        modifier = Modifier.fillMaxSize(),
        columns = if (displayMode == LibraryDisplayMode.List) 1 else columns,
        contentPadding = contentPadding,
    ) {
        headerItem(header)
        globalSearchItem(searchQuery, onGlobalSearchClicked)
        categories.forEach { category ->
            val items = getItemsForCategory(category)
            if (searching && items.isEmpty()) return@forEach
            // A search shows every match, folded sections included
            val isCollapsed = !searching && category.id in collapsed
            item(
                key = "section-${category.id}",
                span = { GridItemSpan(maxLineSpan) },
                contentType = "library_section_header",
            ) {
                LibrarySectionHeader(
                    title = category.visualName,
                    count = items.size,
                    collapsed = isCollapsed,
                    onClick = { onToggleSection(category) },
                    sort = category.sort,
                    onClickSort = { onClickSort(category) },
                )
            }
            if (isCollapsed) return@forEach
            items(
                items = items,
                key = { "${category.id}-${it.id}" },
                contentType = { "library_section_item" },
            ) { libraryItem ->
                val onClick: (LibraryManga) -> Unit = { onClickManga(category, it) }
                val onLongClick: (LibraryManga) -> Unit = { onLongClickManga(category, it) }
                when (displayMode) {
                    LibraryDisplayMode.List ->
                        LibraryListItem(libraryItem, selection, onClick, onLongClick, onClickContinueReading)
                    LibraryDisplayMode.CompactGrid, LibraryDisplayMode.CoverOnlyGrid -> LibraryCompactItem(
                        libraryItem,
                        displayMode is LibraryDisplayMode.CompactGrid,
                        selection,
                        onClick,
                        onLongClick,
                        onClickContinueReading,
                    )
                    LibraryDisplayMode.ComfortableGrid ->
                        LibraryComfortableItem(libraryItem, selection, onClick, onLongClick, onClickContinueReading)
                }
            }
        }
    }
}

/** The label of the sort the sort pill and the sort sheet show. */
@Composable
internal fun LibrarySort.Type.label(): String = stringResource(
    when (this) {
        LibrarySort.Type.Alphabetical -> MR.strings.action_sort_alpha
        LibrarySort.Type.LastRead -> MR.strings.action_sort_last_read
        LibrarySort.Type.LastUpdate -> MR.strings.action_sort_last_manga_update
        LibrarySort.Type.UnreadCount -> MR.strings.action_sort_unread_count
        LibrarySort.Type.TotalChapters -> MR.strings.action_sort_total
        LibrarySort.Type.LatestChapter -> MR.strings.action_sort_latest_chapter
        LibrarySort.Type.ChapterFetchDate -> MR.strings.action_sort_chapter_fetch_date
        LibrarySort.Type.DateAdded -> MR.strings.action_sort_date_added
        LibrarySort.Type.TrackerMean -> MR.strings.action_sort_tracker_score
        LibrarySort.Type.MyScore -> MR.strings.action_sort_my_score
        LibrarySort.Type.Random -> MR.strings.action_sort_random
    },
)

/**
 * A category's header as on iOS: the fold chevron, the bold name, the count in an accent capsule and, when [sort] is
 * given, a pill with the sort that opens the sort sheet.
 */
@Composable
internal fun LibraryCategoryHeader(
    title: String,
    count: Int?,
    collapsed: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    collapsible: Boolean = true,
    sort: LibrarySort? = null,
    onClickSort: (() -> Unit)? = null,
) {
    val rotation by animateFloatAsState(if (collapsed) -90f else 0f, label = "sectionChevron")
    val colors = MaterialTheme.colorScheme
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 8.dp, end = 4.dp, top = 14.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .clip(MaterialTheme.shapes.small)
                .clickable(enabled = collapsible, onClick = onClick),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (collapsible) {
                Icon(
                    imageVector = MaterialSymbols.Rounded.KeyboardArrowDown,
                    contentDescription = null,
                    tint = colors.onSurfaceVariant,
                    modifier = Modifier.size(20.dp).rotate(rotation),
                )
            }
            Text(
                text = title,
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (count != null) {
                Text(
                    text = count.toString(),
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.Bold,
                    color = colors.readableAccent(colors.background),
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(colors.primary.copy(alpha = 0.18f))
                        .padding(horizontal = 7.dp, vertical = 2.dp),
                )
            }
        }
        if (sort != null && onClickSort != null) {
            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(colors.surfaceContainerHigh)
                    .clickable(onClick = onClickSort)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = sort.type.label(),
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.readableAccent(colors.surfaceContainerHigh),
                    maxLines = 1,
                )
                Icon(
                    imageVector = if (sort.isAscending) {
                        MaterialSymbols.Rounded.ArrowUpward
                    } else {
                        MaterialSymbols.Rounded.ArrowDownward
                    },
                    contentDescription = null,
                    tint = colors.readableAccent(colors.surfaceContainerHigh),
                    modifier = Modifier.size(12.dp),
                )
            }
        }
    }
}

@Composable
internal fun LibrarySectionHeader(
    title: String,
    count: Int?,
    collapsed: Boolean,
    onClick: () -> Unit,
    sort: LibrarySort? = null,
    onClickSort: (() -> Unit)? = null,
) {
    LibraryCategoryHeader(
        title = title,
        count = count,
        collapsed = collapsed,
        onClick = onClick,
        sort = sort,
        onClickSort = onClickSort,
    )
}
