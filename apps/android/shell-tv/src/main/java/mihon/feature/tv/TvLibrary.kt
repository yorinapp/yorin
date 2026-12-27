package mihon.feature.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Border
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.FilterChip
import androidx.tv.material3.FilterChipDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import mihon.app.di.appGraph
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.ui.MediaLibrarySort
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.TvFilter
import mihon.feature.media.ui.library.LibraryServers
import mihon.feature.media.ui.library.MediaLibraryGrouping
import mihon.feature.media.ui.library.ServerLibrary
import mihon.feature.media.ui.library.ServerLibraryStatus
import mihon.feature.media.ui.library.SourceFilter
import mihon.feature.media.ui.library.rememberContinueHidden
import mihon.feature.media.ui.library.rememberLibraryServers
import mihon.feature.media.ui.library.rememberServerLibrary
import mihon.feature.media.ui.library.screen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.rememberTvFocusMemory
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen

/**
 * The library, as on desktop: one tab per mode (Anime, Movies & TV, Manga), the mode's categories beside it, and
 * the chosen category's titles as a poster grid, with Continue watching on top.
 */
@Composable
fun TvLibraryPage() {
    val context = LocalContext.current
    val items = rememberTvItems()
    val library = libraryState()
    val hidden by context.appGraph.mediaPreferences.hiddenModes.collectAsState()
    val modes = listOf(MediaMode.ANIME, MediaMode.MOVIES_TV, MediaMode.MANGA).filter { it.name !in hidden }
    var modeName by rememberSaveable { mutableStateOf<String?>(null) }
    val preferred = modes.firstOrNull { it.name == modeName }
        ?: modes.firstOrNull { mode ->
            mode.isMedia && library.entries.any { MediaLibraryGrouping.matches(it.media, mode) }
        }
        ?: modes.singleOrNull()
    val mangaLibrary = if (preferred == MediaMode.MANGA ||
        (preferred == null && !library.loading && MediaMode.MANGA in modes)
    ) {
        rememberTvMangaLibrary()
    } else {
        null
    }
    val mode = preferred ?: MediaMode.MANGA.takeIf { mangaLibrary?.state?.isLibraryEmpty == false }
        ?: modes.firstOrNull()
    var categoryId by rememberSaveable(mode) { mutableStateOf<Long?>(null) }
    val navigator = LocalNavigator.currentOrThrow
    val servers = rememberLibraryServers()
    val serverIds = remember(servers) { servers.map { it.sourceId }.toSet() }
    val sourcePreference = remember(mode) { context.appGraph.mediaPreferences.librarySource(mode ?: MediaMode.ANIME) }
    val sourceRaw by sourcePreference.collectAsState()
    val sourceFilter = remember(sourceRaw, serverIds) { LibraryServers.parse(sourceRaw, serverIds) }
    var addingServer by rememberSaveable { mutableStateOf(false) }
    // A server chip shows that server's own library, as on the phone.
    val shownServer = (sourceFilter as? SourceFilter.Server)
        ?.let { filter -> servers.firstOrNull { it.sourceId == filter.sourceId } }
        ?.takeIf { mode?.isMedia == true }
    val serverLibrary = if (shownServer != null && mode != null) {
        key(shownServer.sourceId) { rememberServerLibrary(shownServer, mode, TvFilter.ALL) }
    } else {
        null
    }
    val inLibrary = stringResource(MR.strings.in_library)
    val manga = mangaLibrary.takeIf { mode == MediaMode.MANGA }

    val allLabel = stringResource(MR.strings.label_library)
    val continueLabel = stringResource(
        if (manga != null) MR.strings.library_section_continue else MR.strings.media_continue_watching,
    )
    val categories: List<Pair<Long?, String>>
    val titles: List<TvItem>
    val continuing: List<TvItem>
    if (mode == null) {
        categories = emptyList()
        titles = emptyList()
        continuing = emptyList()
    } else if (manga != null) {
        // The phone's categories, and the one picked here is the phone's too.
        categories = manga.categories()
        titles = manga.titles.map(manga::card)
        continuing = rememberTvContinueReading()
    } else if (shownServer != null && serverLibrary != null) {
        val saved = ServerLibrary.saved(library.ofMode(mode), shownServer.sourceId)
        categories = emptyList()
        titles = serverLibrary.titles.map { title ->
            TvItem(
                key = "server:${title.url}",
                title = title.title,
                image = title.posterUrl,
                meta = listOfNotNull(title.caption, inLibrary.takeIf { title.url in saved })
                    .joinToString(" · ").ifEmpty { null },
                onClick = {
                    val screen = title.screen(context, shownServer.sourceId)
                    navigator.push(if (title.folder) TvUtilityHostScreen(screen) else screen)
                },
            )
        }
        continuing = emptyList()
    } else {
        val entries = LibraryServers.filter(library.ofMode(mode), sourceFilter, serverIds)
        val tabs = MediaLibraryGrouping.tabs(
            entries = entries,
            categories = library.categories,
            statusCategories = library.statusCategories,
            allLabel = allLabel,
            sort = MediaLibrarySort.LAST_WATCHED,
        ).filter { it.entries.isNotEmpty() }
        categories = listOf<Pair<Long?, String>>(null to "$allLabel  ${entries.size}") +
            tabs.takeIf { it.size > 1 }.orEmpty().map { it.category.id to "${it.category.name}  ${it.entries.size}" }
        val shown = tabs.firstOrNull { it.category.id == categoryId }?.entries
            ?: MediaLibraryGrouping.tabs(entries, emptyList(), emptyMap(), allLabel, MediaLibrarySort.LAST_WATCHED)
                .first().entries
        titles = shown.map { items.library(it) }
        continuing = library.continuing(mode, rememberContinueHidden()).map(items::continuing)
    }

    val selectedCategory = if (manga != null) manga.state.activeCategory?.id else categoryId
    var focused by remember { mutableStateOf<TvItem?>(null) }
    // Back from a title or a server, focus returns to what opened it ("continue/…", "card:…", "servers").
    val memory = rememberTvFocusMemory()
    val target = memory.last
    var restored by remember { mutableStateOf(false) }
    val hasCards = titles.isNotEmpty() || continuing.isNotEmpty()
    LaunchedEffect(hasCards) {
        if (restored || !hasCards) return@LaunchedEffect
        restored = true
        if (target != null) memory.restore()
    }
    val remembered = { key: String -> memory.modifier(key, target) }
    val start = LocalTvContentStart.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val columns = tvPosterColumns(maxWidth, start)
        // Only a card still shown: not a title just removed from the library, nor one on the tab left behind.
        val backdrop = focused?.takeIf { card ->
            titles.any { it.key == card.key } || continuing.any { it.key == card.key }
        }
        TvBackdrop(backdrop)
        TvFocusPadding(72.dp) {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(
                    top = YorinFocusTokens.SafeVertical,
                    bottom = YorinFocusTokens.SafeVertical + 32.dp,
                ),
            ) {
                item(key = "title") {
                    Text(
                        allLabel,
                        style = MaterialTheme.typography.headlineSmall,
                        modifier = Modifier.padding(start = start, bottom = 6.dp),
                    )
                }
                item(key = "modes") {
                    TvChips(
                        options = modes.map { it.name to stringResource(it.label) },
                        selected = mode?.name,
                        onSelect = {
                            modeName = it
                            focused = null
                        },
                    )
                }
                if (mode?.isMedia == true && servers.isNotEmpty()) {
                    item(key = "servers") {
                        Box(remembered("servers")) {
                            TvServersRow(
                                servers,
                                onOpen = { navigator.push(TvUtilityHostScreen(it.screen())) },
                                onAdd = { addingServer = true },
                            )
                        }
                    }
                    item(key = "sources:${mode.name}") {
                        TvChips(
                            options = listOf(
                                SourceFilter.All to stringResource(MR.strings.library_source_all),
                                SourceFilter.SourcesAndAddons to stringResource(MR.strings.library_source_addons),
                            ) + servers.map { SourceFilter.Server(it.sourceId) to it.name },
                            selected = sourceFilter,
                            onSelect = {
                                sourcePreference.set(LibraryServers.format(it))
                                categoryId = null
                            },
                        )
                    }
                }
                if (categories.size > 1) {
                    item(key = "categories:${mode?.name}") {
                        TvChips(
                            options = categories,
                            selected = selectedCategory,
                            onSelect = { id ->
                                if (manga != null && id != null) manga.selectCategory(id) else categoryId = id
                            },
                        )
                    }
                }
                if (continuing.isNotEmpty() && categoryId == null) {
                    item(key = "continue") {
                        TvRow(
                            TvRowData("continue", continueLabel, continuing, wide = manga == null),
                            onFocus = {
                                focused = it
                                memory.last = "continue/${it.key}"
                            },
                            restore = target?.takeIf { it.startsWith("continue/") }?.removePrefix("continue/"),
                            restoreFocus = memory.requester,
                        )
                    }
                }
                if (shownServer != null && serverLibrary != null &&
                    (titles.isEmpty() || serverLibrary.loading || serverLibrary.error != null)
                ) {
                    item(key = "serverStatus") {
                        Box(remembered("serverStatus")) {
                            ServerLibraryStatus(
                                serverLibrary,
                                shownServer,
                                onOpen = { navigator.push(TvUtilityHostScreen(shownServer.screen())) },
                            )
                        }
                    }
                } else if (titles.isEmpty() && !library.loading && mangaLibrary?.loading != true) {
                    item(key = "empty") {
                        Text(
                            stringResource(
                                if (manga?.state?.hasActiveFilters == true) {
                                    MR.strings.information_no_entries_found
                                } else {
                                    MR.strings.tvui_library_empty
                                },
                            ),
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(
                                start = start,
                                top = TvDimens.EmptyTopInline,
                                end = YorinFocusTokens.SafeHorizontal,
                            ),
                        )
                    }
                }
                val rows = titles.chunked(columns)
                rows.forEachIndexed { index, row ->
                    item(key = "row:${mode?.name}:$selectedCategory:$index") {
                        if (index == rows.lastIndex) LaunchedEffect(titles.size) { serverLibrary?.more() }
                        TvPosterRow(first = index == 0) {
                            row.forEach { item ->
                                TvCard(
                                    item,
                                    width = TvDimens.PosterWidth,
                                    wide = false,
                                    onFocus = { focused = item },
                                    modifier = remembered("card:${item.key}"),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
    if (addingServer) AddServerSheet(onDismissRequest = { addingServer = false })
}

private val MediaMode.label
    get() = when (this) {
        MediaMode.ANIME -> MR.strings.media_mode_anime
        MediaMode.MOVIES_TV -> MR.strings.media_mode_movies_tv
        MediaMode.MANGA -> MR.strings.media_mode_manga
        MediaMode.NOVELS -> MR.strings.media_mode_novels
    }

/** How many posters fit across a grid that starts at [start]. */
internal fun tvPosterColumns(maxWidth: Dp, start: Dp): Int =
    (
        (maxWidth - start - YorinFocusTokens.SafeHorizontal + TvDimens.CardGap) /
            (TvDimens.PosterWidth + TvDimens.CardGap)
        )
        .toInt().coerceAtLeast(1)

/** One row of a poster grid built from rows. */
@Composable
internal fun TvPosterRow(first: Boolean, content: @Composable RowScope.() -> Unit) {
    Row(
        Modifier.padding(
            start = LocalTvContentStart.current,
            end = YorinFocusTokens.SafeHorizontal,
            top = if (first) 28.dp else 20.dp,
            bottom = 14.dp,
        ),
        horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
        content = content,
    )
}

@Composable
internal fun tvChipPadding() = PaddingValues(
    start = LocalTvContentStart.current,
    end = YorinFocusTokens.SafeHorizontal,
    top = 16.dp,
    bottom = 18.dp,
)

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
internal fun TvChip(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    selected: Boolean = false,
    leadingIcon: (@Composable () -> Unit)? = null,
) {
    FilterChip(
        selected = selected,
        onClick = onClick,
        modifier = modifier,
        leadingIcon = leadingIcon,
        scale = FilterChipDefaults.scale(focusedScale = 1.06f),
        border = FilterChipDefaults.border(
            border = Border.None,
            focusedBorder = Border.None,
            selectedBorder = Border.None,
            focusedSelectedBorder = Border.None,
        ),
        colors = FilterChipDefaults.colors(
            containerColor = Color.White.copy(alpha = 0.08f),
            selectedContainerColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.35f),
            selectedContentColor = MaterialTheme.colorScheme.onSurface,
            focusedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
            focusedSelectedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedSelectedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
    ) {
        Text(label, style = MaterialTheme.typography.labelLarge, maxLines = 1)
    }
}

/** A row of tabs as chips: the selected one tinted, the focused one white. */
@Composable
internal fun <T> TvChips(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    /** Taken by the selected chip, to move focus there. */
    selectedFocus: FocusRequester? = null,
    state: LazyListState = rememberLazyListState(),
) {
    LazyRow(
        state = state,
        modifier = Modifier.tvRow().focusRestorer(),
        contentPadding = tvChipPadding(),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        items(options, key = { it.first.toString() }) { (value, label) ->
            TvChip(
                label = label,
                selected = value == selected,
                onClick = { onSelect(value) },
                modifier = if (selectedFocus != null && value == selected) {
                    Modifier.focusRequester(selectedFocus)
                } else {
                    Modifier
                },
            )
        }
    }
}
