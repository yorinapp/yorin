package mihon.feature.tv

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Border
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.FilterChip
import androidx.tv.material3.FilterChipDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.util.formattedMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.app.di.appGraph
import mihon.feature.media.download.DownloadPhase
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.ui.MediaLibrarySort
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaModes
import mihon.feature.media.ui.TvFilter
import mihon.feature.media.ui.library.LibraryServers
import mihon.feature.media.ui.library.MediaLibraryGrouping
import mihon.feature.media.ui.library.ServerLibrary
import mihon.feature.media.ui.library.ServerLibraryStatus
import mihon.feature.media.ui.library.SourceFilter
import mihon.feature.media.ui.library.rememberLibraryServers
import mihon.feature.media.ui.library.rememberServerLibrary
import mihon.feature.media.ui.library.screen
import mihon.feature.novels.ui.NovelDetailScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.FilterList
import shiori.domain.novel.model.LibraryNovel
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.rememberTvFocusMemory
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen

@Composable
fun TvLibraryPage(activeMode: MediaMode? = null) {
    val context = LocalContext.current
    val items = rememberTvItems()
    val library = libraryState()
    val prefs = context.appGraph.mediaPreferences
    val hidden by prefs.hiddenModes.collectAsState()
    val mediaEnabled by prefs.enabled.collectAsState()
    val novelsEnabled by prefs.novelsEnabled.collectAsState()
    val modes = MediaModes.visible(hidden, mediaEnabled, novelsEnabled)
    var modeName by rememberSaveable { mutableStateOf<String?>(null) }
    val preferred = activeMode ?: modes.firstOrNull { it.name == modeName }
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
    var allCategories by rememberSaveable(mode) { mutableStateOf(false) }
    val navigator = LocalNavigator.currentOrThrow
    val servers = rememberLibraryServers()
    val serverIds = remember(servers) { servers.map { it.sourceId }.toSet() }
    val sourcePreference = remember(mode) { context.appGraph.mediaPreferences.librarySource(mode ?: MediaMode.ANIME) }
    val sourceRaw by sourcePreference.collectAsState()
    val sourceFilter = remember(sourceRaw, serverIds) { LibraryServers.parse(sourceRaw, serverIds) }
    var addingServer by rememberSaveable { mutableStateOf(false) }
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

    var panel by rememberSaveable { mutableStateOf(false) }
    val columnPreference = context.appGraph.libraryPreferences.landscapeColumns
    val savedColumns by columnPreference.collectAsState()
    val columns = when (savedColumns) {
        5, 7, 8 -> savedColumns
        else -> 7
    }
    var sort by rememberSaveable(mode) { mutableStateOf(MediaLibrarySort.LAST_WATCHED) }
    var unread by rememberSaveable(mode) { mutableStateOf(false) }
    var downloaded by rememberSaveable(mode) { mutableStateOf(false) }
    var badges by rememberSaveable(mode) { mutableStateOf(true) }
    val accent = TvModeAccents.forMode(mode)
    val categories: List<TvLibraryCategory>
    val titles: List<TvItem>
    val total: Int
    val books = if (mode == MediaMode.NOVELS) {
        produceState<Result<Map<LibraryNovel, Any?>>?>(null, context, downloaded) {
            value = runCatching {
                withContext(Dispatchers.IO) {
                    val files = context.appGraph.novelFiles
                    context.appGraph.novelRepository.getLibrary()
                        .filter { !downloaded || it.novel.filePath != null || files.hasDownloads(it.id) }
                        .associateWith { files.cover(it.novel) }
                }
            }.onFailure { if (it is CancellationException) throw it }
        }.value
    } else {
        null
    }
    val bookError = books?.exceptionOrNull()
    if (mode == null) {
        categories = emptyList()
        titles = emptyList()
        total = 0
    } else if (mode == MediaMode.NOVELS) {
        val covers = books?.getOrNull().orEmpty()
        val entries = covers.keys.filter { !unread || it.unread > 0 }
        val sorted = when (sort) {
            MediaLibrarySort.TITLE -> entries.sortedBy { it.novel.title.lowercase() }
            MediaLibrarySort.LAST_WATCHED -> entries.sortedByDescending { it.lastRead }
            MediaLibrarySort.DATE_ADDED -> entries.sortedByDescending { it.novel.dateAdded }
            MediaLibrarySort.NEW_EPISODES -> entries.sortedByDescending { it.latestFetch }
            MediaLibrarySort.UNWATCHED_EPISODES -> entries.sortedByDescending { it.unread }
        }
        categories = emptyList()
        total = entries.size
        titles = sorted.sortedByDescending { it.pinnedAt }.map { entry ->
            val novel = entry.novel
            TvItem(
                key = "novel:${novel.id}",
                title = novel.title,
                image = covers[entry],
                meta = novel.author,
                accent = accent,
                progress = entry.progress.toFloat().takeIf { it > 0f && it < 1f },
                unreadCount = entry.unread.toInt().takeIf { badges && it > 0 },
                onClick = { navigator.push(TvUtilityHostScreen(NovelDetailScreen(novel.id))) },
            )
        }
    } else if (manga != null) {
        val default = stringResource(MR.strings.label_default)
        val groups = manga.state.displayedCategories.associateWith { category ->
            manga.state.getItemsForCategory(category).filter {
                (!unread || it.unreadCount > 0) && (!downloaded || it.downloadCount > 0 || it.isLocal)
            }
        }
        categories = groups.map { (category, entries) ->
            TvLibraryCategory(category.id, if (category.isSystemCategory) default else category.name, entries.size)
        }
        total = groups.values.flatten().distinctBy { it.id }.size
        val entries = manga.state.activeCategory?.let(groups::get).orEmpty()
        val sorted = when (sort) {
            MediaLibrarySort.TITLE -> entries.sortedBy { it.libraryManga.manga.title.lowercase() }
            MediaLibrarySort.LAST_WATCHED -> entries.sortedByDescending { it.libraryManga.lastRead }
            MediaLibrarySort.DATE_ADDED -> entries.sortedByDescending { it.libraryManga.manga.favoriteAt }
            MediaLibrarySort.NEW_EPISODES -> entries.sortedByDescending { it.libraryManga.latestUpload }
            MediaLibrarySort.UNWATCHED_EPISODES -> entries.sortedByDescending { it.unreadCount }
        }
        titles = sorted.sortedByDescending { it.pinnedAt }.map { entry ->
            val book = entry.libraryManga
            manga.card(entry).poster(
                accent,
                entry.unreadCount.toInt().takeIf { badges },
                book.readCount.toFloat() / book.totalChapters.coerceAtLeast(1),
            )
        }
    } else if (shownServer != null && serverLibrary != null) {
        val saved = ServerLibrary.saved(library.ofMode(mode), shownServer.sourceId)
        categories = emptyList()
        total = serverLibrary.titles.size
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
    } else {
        val offline = if (downloaded) {
            val downloads = context.appGraph.mediaDownloads
            LaunchedEffect(downloads) { downloads.start() }
            val queue by downloads.items.collectAsStateWithLifecycle()
            queue.filter { it.phase == DownloadPhase.DONE }.map { it.info.mediaId }.toSet()
        } else {
            emptySet()
        }
        val entries = LibraryServers.filter(library.ofMode(mode), sourceFilter, serverIds).filter { entry ->
            (!unread || entry.unwatched > 0) &&
                (!downloaded || entry.media.id in offline || entry.groupedIds.any { it in offline })
        }
        total = entries.size
        val all = stringResource(MR.strings.all)
        val tabs = MediaLibraryGrouping.tabs(entries, library.categories, library.statusCategories, all, sort)
            .filter { it.entries.isNotEmpty() }
        categories = if (tabs.size > 1) {
            tabs.map { TvLibraryCategory(it.category.id, it.category.name, it.entries.size) } +
                TvLibraryCategory(null, all, total)
        } else {
            emptyList()
        }
        val selectedId = categoryId ?: tabs.firstOrNull()?.category?.id.takeUnless { allCategories }
        val shown = tabs.firstOrNull { it.category.id == selectedId && tabs.size > 1 }?.entries
            ?: MediaLibraryGrouping.tabs(entries, emptyList(), emptyMap(), all, sort).first().entries
        titles = shown.map { entry ->
            val resume = entry.resume
            val progress = if (resume != null && resume.durationMs > 0 && entry.total > 0) {
                (entry.seen + resume.positionMs.toFloat() / resume.durationMs) / entry.total
            } else {
                entry.progress
            }
            items.library(entry).poster(accent, entry.newEpisodes.takeIf { badges }, progress)
        }
    }

    val memory = rememberTvFocusMemory()
    val target = memory.last
    var restored by remember { mutableStateOf(false) }
    LaunchedEffect(titles.isNotEmpty()) {
        if (restored || titles.isEmpty()) return@LaunchedEffect
        restored = true
        if (target != null) memory.restore()
    }
    val selected = manga?.state?.activeCategory?.id
        ?: (categoryId ?: categories.firstOrNull()?.id.takeUnless { allCategories })
            ?.takeIf { id -> categories.any { it.id == id } }
    TvLibraryShowcase(
        mode = mode,
        titles = titles,
        total = total,
        categories = categories,
        selected = selected,
        columns = columns,
        sort = sort,
        server = shownServer?.name,
        onPanel = { panel = true },
        onCategory = { id ->
            if (manga != null && id != null) {
                manga.selectCategory(id)
            } else {
                categoryId = id
                allCategories = id == null
            }
        },
        cardModifier = { memory.modifier("card:${it.key}", target) },
        onMore = { serverLibrary?.more() },
        beforeGrid = {
            if (activeMode == null && modes.size > 1) {
                item("modes") {
                    TvChips(modes.map { it.name to stringResource(it.label) }, mode?.name, { modeName = it })
                }
            }
            if (shownServer != null && serverLibrary != null &&
                (titles.isEmpty() || serverLibrary.loading || serverLibrary.error != null)
            ) {
                item("serverStatus") {
                    ServerLibraryStatus(
                        serverLibrary,
                        shownServer,
                        onOpen = { navigator.push(TvUtilityHostScreen(shownServer.screen())) },
                    )
                }
            } else if (bookError != null) {
                item("error") { TvEmpty(with(context) { bookError.formattedMessage }) }
            } else if (titles.isEmpty() && !library.loading && mangaLibrary?.loading != true &&
                (mode != MediaMode.NOVELS || books != null)
            ) {
                item("empty") {
                    TvEmpty(
                        stringResource(
                            if (unread || downloaded || manga?.state?.hasActiveFilters == true) {
                                MR.strings.information_no_entries_found
                            } else {
                                MR.strings.tvui_library_empty
                            },
                        ),
                    )
                }
            }
        },
        afterGrid = {
            if (mode?.isMedia == true && servers.isNotEmpty()) {
                item("servers") {
                    Box(memory.modifier("servers", target)) {
                        TvServersRow(
                            servers,
                            onOpen = { navigator.push(TvUtilityHostScreen(it.screen())) },
                            onAdd = { addingServer = true },
                        )
                    }
                }
            }
        },
    )
    if (panel) {
        TvLibraryFilterPanel(mode, onDismiss = { panel = false }) { first ->
            TvLibraryFilterShowcase(
                mode = mode,
                sort = sort,
                columns = columns,
                unread = unread,
                downloaded = downloaded,
                badges = badges,
                first = first,
                server = shownServer != null,
                onSort = { sort = it },
                onColumns = { columnPreference.set(it) },
                onUnread = { unread = !unread },
                onDownloaded = { downloaded = !downloaded },
                onBadges = { badges = !badges },
            )
            if (mode?.isMedia == true && servers.isNotEmpty()) {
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
    }
    if (addingServer) AddServerSheet(onDismissRequest = { addingServer = false })
}

private fun TvItem.poster(accent: Color, count: Int?, progress: Float) = TvItem(
    key = key,
    title = title,
    image = image,
    meta = meta,
    accent = accent,
    progress = progress,
    unreadCount = count,
    onClick = onClick,
    onLongClick = onLongClick,
)

internal data class TvLibraryCategory(val id: Long?, val name: String, val count: Int)

@Composable
internal fun TvLibraryShowcase(
    titles: List<TvItem>,
    mode: MediaMode? = MediaMode.ANIME,
    total: Int = titles.size,
    categories: List<TvLibraryCategory> = emptyList(),
    selected: Long? = categories.firstOrNull()?.id,
    columns: Int = 7,
    sort: MediaLibrarySort = MediaLibrarySort.LAST_WATCHED,
    server: String? = null,
    onPanel: () -> Unit = {},
    onCategory: (Long?) -> Unit = {},
    cardModifier: (TvItem) -> Modifier = { Modifier },
    onMore: () -> Unit = {},
    beforeGrid: LazyListScope.() -> Unit = {},
    afterGrid: LazyListScope.() -> Unit = {},
) {
    val start = LocalTvContentStart.current
    val end = YorinFocusTokens.SafeHorizontal
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val width = (maxWidth - start - end - TvDimens.CardGap * (columns - 1)) / columns
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(vertical = YorinFocusTokens.SafeVertical),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            item("title") {
                Row(
                    Modifier.fillMaxWidth().padding(start = start, end = end),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Text(stringResource(MR.strings.label_library), style = TvType.Title, color = TvPalette.TextPrimary)
                    Text(
                        stringResource(
                            MR.strings.tvui_library_titles_count,
                            mode?.let { stringResource(it.label) }.orEmpty(),
                            total,
                        ),
                        style = TvType.Body,
                        color = TvPalette.TextSecondary,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                    )
                    TvPillButton(
                        server ?: stringResource(MR.strings.tvui_library_sort_prefix, sort.label(mode)),
                        onPanel,
                        icon = MaterialSymbols.Rounded.FilterList,
                    )
                    TvPillButton(stringResource(MR.strings.action_filter), onPanel)
                }
            }
            beforeGrid()
            if (categories.size > 1) {
                item("categories:$mode") {
                    LazyRow(
                        modifier = Modifier.tvRow().focusRestorer(),
                        contentPadding = PaddingValues(start = start, end = end),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        items(categories, key = { it.id.toString() }) { category ->
                            TvFilterPill(
                                category.name,
                                category.id == selected,
                                { onCategory(category.id) },
                                count = category.count.toString(),
                            )
                        }
                    }
                }
            }
            val rows = titles.chunked(columns)
            rows.forEachIndexed { index, row ->
                item("row:$mode:$selected:$index") {
                    if (index == rows.lastIndex) LaunchedEffect(titles.size) { onMore() }
                    Row(Modifier.padding(start = start, end = end), Arrangement.spacedBy(TvDimens.CardGap)) {
                        row.forEach { TvCard(it, width, wide = false, onFocus = {}, modifier = cardModifier(it)) }
                    }
                }
            }
            afterGrid()
        }
    }
}

@Composable
private fun MediaLibrarySort.label(mode: MediaMode?): String {
    val manga = mode == MediaMode.MANGA || mode == MediaMode.NOVELS
    return when (this) {
        MediaLibrarySort.TITLE ->
            stringResource(MR.strings.media_library_sort_title) + " " + stringResource(MR.strings.src_sort_az)
        MediaLibrarySort.LAST_WATCHED ->
            stringResource(if (manga) MR.strings.action_sort_last_read else MR.strings.media_library_sort_last_watched)
        MediaLibrarySort.DATE_ADDED -> stringResource(MR.strings.media_library_sort_date_added)
        MediaLibrarySort.NEW_EPISODES ->
            stringResource(
                if (manga) MR.strings.action_sort_latest_chapter else MR.strings.media_library_sort_new_episodes,
            )
        MediaLibrarySort.UNWATCHED_EPISODES ->
            stringResource(if (manga) MR.strings.action_sort_unread_count else MR.strings.media_library_sort_unwatched)
    }
}

@Composable
private fun TvLibraryFilterPanel(
    mode: MediaMode?,
    onDismiss: () -> Unit,
    content: @Composable (FocusRequester) -> Unit,
) {
    TvSidePanel(
        title = stringResource(MR.strings.tvui_library_filter_display),
        eyebrow = listOfNotNull(stringResource(MR.strings.label_library), mode?.let { stringResource(it.label) })
            .joinToString(" · "),
        onDismissRequest = onDismiss,
    ) { first ->
        item { Column { content(first) } }
    }
}

@Composable
internal fun TvLibraryFilterShowcase(
    mode: MediaMode? = MediaMode.ANIME,
    sort: MediaLibrarySort = MediaLibrarySort.LAST_WATCHED,
    columns: Int = 7,
    unread: Boolean = false,
    downloaded: Boolean = false,
    badges: Boolean = true,
    server: Boolean = false,
    first: FocusRequester? = null,
    onSort: (MediaLibrarySort) -> Unit = {},
    onColumns: (Int) -> Unit = {},
    onUnread: () -> Unit = {},
    onDownloaded: () -> Unit = {},
    onBadges: () -> Unit = {},
) {
    val accent = TvModeAccents.forMode(mode)
    val localFirst = remember { FocusRequester() }
    val targetFirst = first ?: localFirst
    if (first == null) {
        LaunchedEffect(Unit) {
            withFrameNanos {}
            runCatching { localFirst.requestFocus() }
        }
    }
    val initial = Modifier.focusRequester(targetFirst)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (first == null) {
            Text(
                stringResource(MR.strings.tvui_library_filter_display),
                style = TvType.PanelTitle,
                color = TvPalette.TextPrimary,
            )
        }
        if (!server) {
            Text(stringResource(MR.strings.action_filter), style = TvType.Caption, color = TvPalette.TextSecondary)
            TvSettingCard(
                stringResource(
                    if (mode == MediaMode.MANGA || mode == MediaMode.NOVELS) {
                        MR.strings.action_filter_unread
                    } else {
                        MR.strings.media_library_sort_unwatched
                    },
                ),
                onUnread,
                modifier = initial,
                checked = unread,
                accent = accent,
                gapColor = TvPalette.SidePanel,
            )
            TvSettingCard(
                stringResource(MR.strings.label_downloaded),
                onDownloaded,
                checked = downloaded,
                accent = accent,
                gapColor = TvPalette.SidePanel,
            )
            TvSettingCard(
                stringResource(MR.strings.tvui_library_sort_by),
                onClick = { onSort(MediaLibrarySort.entries[(sort.ordinal + 1) % MediaLibrarySort.entries.size]) },
                trailingText = sort.label(mode),
                trailingTextColor = accent,
                gapColor = TvPalette.SidePanel,
            )
        }
        Text(stringResource(MR.strings.tvui_library_grid_size), style = TvType.Caption, color = TvPalette.TextSecondary)
        LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            val sizes = listOf(
                8 to MR.strings.tvui_library_grid_small,
                7 to MR.strings.tvui_library_grid_medium,
                5 to MR.strings.tvui_library_grid_large,
            )
            items(sizes) { (size, label) ->
                TvFilterPill(
                    stringResource(label),
                    columns == size,
                    { onColumns(size) },
                    modifier = if (server && size == 8) initial else Modifier,
                )
            }
        }
        if (!server) {
            TvSettingCard(
                stringResource(
                    if (mode == MediaMode.MANGA || mode == MediaMode.NOVELS) {
                        MR.strings.action_display_unread_badge
                    } else {
                        MR.strings.media_library_sort_new_episodes
                    },
                ),
                onBadges,
                checked = badges,
                accent = accent,
                gapColor = TvPalette.SidePanel,
            )
        }
    }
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
