package mihon.feature.tv

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.history.HistoryUiModel
import eu.kanade.presentation.manga.DownloadAction
import eu.kanade.presentation.util.formatChapterNumber
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.ui.history.HistoryViewModel
import eu.kanade.tachiyomi.ui.library.LibraryItem
import eu.kanade.tachiyomi.ui.library.LibrarySettingsViewModel
import eu.kanade.tachiyomi.ui.library.LibraryViewModel
import eu.kanade.tachiyomi.ui.reader.ReaderActivity
import eu.kanade.tachiyomi.ui.updates.UpdatesViewModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.preference.TriState
import tachiyomi.domain.category.model.Category
import tachiyomi.domain.history.model.HistoryWithRelations
import tachiyomi.domain.library.model.LibrarySort
import tachiyomi.domain.library.model.sort
import tachiyomi.domain.library.service.LibraryPreferences
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.source.local.isLocal

/**
 * The manga library as the phone's Library tab builds it (categories, sort, filters, unread counts), shared with the
 * phone through the same view models and preferences, plus the TV's panels for a title's actions, sort and filters.
 */
class TvMangaLibrary internal constructor(
    private val context: Context,
    private val navigator: Navigator,
    private val scope: CoroutineScope,
    val viewModel: LibraryViewModel,
    private val stateHolder: State<LibraryViewModel.State>,
) {
    val state: LibraryViewModel.State get() = stateHolder.value

    internal var panel by mutableStateOf<TvMangaLibraryPanel?>(null)

    var updateStatus by mutableStateOf<String?>(null)
        private set

    val loading get() = state.isLoading

    val titles: List<LibraryItem>
        get() = state.activeCategory?.let(state::getItemsForCategory).orEmpty()

    @Composable
    fun categories(): List<Pair<Long, String>> {
        val default = stringResource(MR.strings.label_default)
        return state.displayedCategories.map { category ->
            val name = if (category.isSystemCategory) default else category.name
            category.id to "$name  ${state.getItemsForCategory(category).size}"
        }
    }

    fun selectCategory(id: Long) {
        val index = state.displayedCategories.indexOfFirst { it.id == id }
        if (index >= 0) viewModel.updateActiveCategoryIndex(index)
    }

    /** A library title: OK opens its page; a long press or MENU its actions. */
    fun card(item: LibraryItem) = TvItem(
        key = "library:${item.id}",
        title = item.libraryManga.manga.title,
        image = item.libraryManga.manga.asMangaCover(),
        accent = TvAccents.Manga,
        badge = item.badges.unreadCount.takeIf { it > 0 }?.toString(),
        onLongClick = { panel = TvMangaLibraryPanel.Actions(item) },
        onClick = { navigator.push(TvMangaDetailScreen(item.id)) },
    )

    fun continueReading(item: LibraryItem) {
        scope.launch {
            val chapter = viewModel.getNextUnreadChapter(item.libraryManga.manga)
            if (chapter != null) {
                context.startActivity(ReaderActivity.newIntent(context, chapter.mangaId, chapter.id))
            } else {
                navigator.push(TvMangaDetailScreen(item.id))
            }
        }
    }

    fun update(category: Category?) {
        scope.launch {
            updateStatus = context.stringResource(viewModel.startLibraryUpdate(category).messageRes)
        }
    }

    fun openRandom() {
        displayedTitles.randomOrNull()?.let { navigator.push(TvMangaDetailScreen(it.id)) }
    }

    /** Runs one of the phone's selection actions on [item] alone. */
    fun onItem(item: LibraryItem, action: LibraryViewModel.() -> Unit) {
        val category = state.activeCategory ?: return
        viewModel.clearSelection()
        viewModel.toggleSelection(category, item.libraryManga)
        viewModel.action()
    }
}

internal sealed interface TvMangaLibraryPanel {
    data class Actions(val item: LibraryItem) : TvMangaLibraryPanel
    data class Download(val item: LibraryItem) : TvMangaLibraryPanel
    data class Categories(val item: LibraryItem) : TvMangaLibraryPanel
    data class Remove(val item: LibraryItem) : TvMangaLibraryPanel
    data object Options : TvMangaLibraryPanel
    data object Sort : TvMangaLibraryPanel
    data object Filter : TvMangaLibraryPanel
    data object Update : TvMangaLibraryPanel
}

/** The manga library and its panels; the panels show while the page that called this is on screen. */
@Composable
fun rememberTvMangaLibrary(): TvMangaLibrary {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val viewModel = metroViewModel<LibraryViewModel>()
    val state = viewModel.state.collectAsStateWithLifecycle()
    val library = remember(viewModel, navigator) { TvMangaLibrary(context, navigator, scope, viewModel, state) }
    TvMangaPanels(library)
    return library
}

private val TvMangaLibrary.displayedTitles: List<LibraryItem>
    get() = state.displayedCategories.flatMap(state::getItemsForCategory).distinctBy { it.id }

fun TvMangaLibrary.openOptions() {
    panel = TvMangaLibraryPanel.Options
}

@Composable
fun TvMangaLibrary.categoryRows(): List<TvRowData> {
    val categories = state.displayedCategories
    val default = stringResource(if (categories.size == 1) MR.strings.tvui_your_manga else MR.strings.label_default)
    return remember(this, state, default) {
        categories.mapNotNull { category ->
            val items = state.getItemsForCategory(category)
            if (items.isEmpty()) return@mapNotNull null
            TvRowData(
                key = "category:${category.id}",
                title = if (category.isSystemCategory) default else category.name,
                items = items.map(::card),
            )
        }
    }
}

@Composable
fun rememberTvMangaHero(library: TvMangaLibrary, reading: List<TvItem>, updates: List<TvItem>): List<TvItem> {
    val navigator = LocalNavigator.currentOrThrow
    val titles = remember(library.state) { library.displayedTitles }
    val history = remember(reading) { reading.associateBy { it.key.removePrefix("reading:").toLongOrNull() } }
    val recent = remember(updates) { updates.associateBy { it.key.removePrefix("update:").toLongOrNull() } }
    val picks = remember(titles, reading, updates) {
        val byId = titles.associateBy { it.id }
        val items = titles.asSequence()
        val continuing = history.keys.asSequence().filterNotNull().mapNotNull(byId::get)
        val started = items.filter { it.libraryManga.hasStarted && it.unreadCount > 0 }
        val unread = items.filter { it.unreadCount > 0 }
        val updated = recent.keys.asSequence().filterNotNull().mapNotNull(byId::get)
        (continuing + started + unread + updated + items)
            .distinctBy { it.id }
            .take(5)
            .toList()
    }
    return picks.map { item ->
        val manga = item.libraryManga.manga
        val resume = history[item.id]
        val started = resume != null || item.libraryManga.hasStarted
        val status = when (manga.status) {
            SManga.ONGOING.toLong() -> MR.strings.ongoing
            SManga.COMPLETED.toLong() -> MR.strings.completed
            SManga.LICENSED.toLong() -> MR.strings.licensed
            SManga.PUBLISHING_FINISHED.toLong() -> MR.strings.publishing_finished
            SManga.CANCELLED.toLong() -> MR.strings.cancelled
            SManga.ON_HIATUS.toLong() -> MR.strings.on_hiatus
            else -> null
        }
        TvItem(
            key = "hero:${manga.id}",
            title = manga.title,
            image = manga.asMangaCover(),
            accent = TvAccents.Manga,
            eyebrow = when {
                started -> stringResource(MR.strings.library_section_continue)
                item.id in recent -> stringResource(MR.strings.label_recent_updates)
                else -> stringResource(MR.strings.tvui_your_manga)
            },
            meta = listOfNotNull(
                manga.author?.trim()?.takeIf { it.isNotEmpty() },
                item.unreadCount.takeIf { it > 0 }?.let { stringResource(MR.strings.chapters_unread_count, it) },
                status?.let { stringResource(it) },
            ).joinToString("  ·  ").ifBlank { null },
            description = remember(manga.description) { manga.description?.let(::plainText) },
            playLabel = stringResource(if (started) MR.strings.action_resume else MR.strings.action_start),
            onPlay = resume?.onClick ?: { library.continueReading(item) },
            onClick = { navigator.push(TvMangaDetailScreen(manga.id)) },
        )
    }
}

/** The phone's sort options (LibrarySettingsDialog), Tracker score only with a tracker signed in. */
private fun sortOptions(trackers: Boolean) = listOfNotNull(
    MR.strings.action_sort_alpha to LibrarySort.Type.Alphabetical,
    MR.strings.action_sort_total to LibrarySort.Type.TotalChapters,
    MR.strings.action_sort_last_read to LibrarySort.Type.LastRead,
    MR.strings.action_sort_last_manga_update to LibrarySort.Type.LastUpdate,
    MR.strings.action_sort_unread_count to LibrarySort.Type.UnreadCount,
    MR.strings.action_sort_latest_chapter to LibrarySort.Type.LatestChapter,
    MR.strings.action_sort_chapter_fetch_date to LibrarySort.Type.ChapterFetchDate,
    MR.strings.action_sort_date_added to LibrarySort.Type.DateAdded,
    (MR.strings.action_sort_tracker_score to LibrarySort.Type.TrackerMean).takeIf { trackers },
    MR.strings.action_sort_my_score to LibrarySort.Type.MyScore,
    MR.strings.action_sort_random to LibrarySort.Type.Random,
)

@Composable
private fun TvMangaPanels(library: TvMangaLibrary) {
    val panel = library.panel ?: return
    val close = { library.panel = null }
    when (panel) {
        is TvMangaLibraryPanel.Actions -> ActionsPanel(library, panel.item, close)
        is TvMangaLibraryPanel.Download -> TvChoicePanel(
            title = stringResource(MR.strings.action_download),
            choices = listOf(
                DownloadAction.NEXT_1_CHAPTER.name to pluralStringResource(MR.plurals.download_amount, 1, 1),
                DownloadAction.NEXT_5_CHAPTERS.name to pluralStringResource(MR.plurals.download_amount, 5, 5),
                DownloadAction.NEXT_10_CHAPTERS.name to pluralStringResource(MR.plurals.download_amount, 10, 10),
                DownloadAction.NEXT_25_CHAPTERS.name to pluralStringResource(MR.plurals.download_amount, 25, 25),
                DownloadAction.UNREAD_CHAPTERS.name to stringResource(MR.strings.download_unread),
                DownloadAction.BOOKMARKED_CHAPTERS.name to stringResource(MR.strings.download_bookmarked),
            ),
            current = null,
            onDismissRequest = close,
        ) { action ->
            close()
            library.onItem(panel.item) { performDownloadAction(DownloadAction.valueOf(action)) }
        }
        is TvMangaLibraryPanel.Categories -> CategoriesPanel(library, panel.item, close)
        is TvMangaLibraryPanel.Remove -> RemovePanel(library, panel.item, close)
        TvMangaLibraryPanel.Options -> OptionsPanel(library, close)
        TvMangaLibraryPanel.Sort -> SortPanel(library, close)
        TvMangaLibraryPanel.Filter -> FilterPanel(close)
        TvMangaLibraryPanel.Update -> {
            val category = library.state.activeCategory
            TvChoicePanel(
                title = stringResource(MR.strings.action_update_library),
                choices = listOfNotNull(
                    "library" to stringResource(MR.strings.action_update_library),
                    category?.let {
                        val name = if (it.isSystemCategory) stringResource(MR.strings.label_default) else it.name
                        "category" to "${stringResource(MR.strings.action_update_category)}: $name"
                    },
                ),
                current = null,
                onDismissRequest = close,
            ) { choice ->
                close()
                library.update(category.takeIf { choice == "category" })
            }
        }
    }
}

@Composable
private fun OptionsPanel(library: TvMangaLibrary, close: () -> Unit) {
    val navigator = LocalNavigator.currentOrThrow
    val sort = library.state.activeCategory.sort
    val label = stringResource(sortOptions(trackers = true).first { it.second == sort.type }.first)
    val direction = when {
        sort.type == LibrarySort.Type.Random -> null
        sort.isAscending -> stringResource(MR.strings.action_asc)
        else -> stringResource(MR.strings.action_desc)
    }
    TvSidePanel(title = stringResource(MR.strings.tvui_your_manga), onDismissRequest = close) { first ->
        item(key = "browse") {
            TvPanelRow(
                label = stringResource(MR.strings.tvui_browse_sources),
                selected = false,
                onClick = {
                    close()
                    navigator.push(TvMangaBrowseScreen())
                },
                modifier = Modifier.focusRequester(first),
            )
        }
        item(key = "history") {
            TvPanelRow(
                label = stringResource(MR.strings.history),
                selected = false,
                onClick = {
                    close()
                    navigator.push(TvMangaHistoryScreen())
                },
            )
        }
        item(key = "downloads") {
            TvPanelRow(
                label = stringResource(MR.strings.label_download_queue),
                selected = false,
                onClick = {
                    close()
                    navigator.push(TvDownloadQueueScreen())
                },
            )
        }
        item(key = "sort") {
            TvPanelRow(
                label = stringResource(MR.strings.action_sort),
                selected = false,
                supporting = listOfNotNull(label, direction).joinToString(" · "),
                onClick = { library.panel = TvMangaLibraryPanel.Sort },
            )
        }
        item(key = "filter") {
            TvPanelRow(
                label = stringResource(MR.strings.action_filter),
                selected = false,
                supporting = if (library.state.hasActiveFilters) stringResource(MR.strings.on) else null,
                onClick = { library.panel = TvMangaLibraryPanel.Filter },
            )
        }
        item(key = "update") {
            TvPanelRow(
                label = stringResource(MR.strings.action_update_library),
                selected = false,
                supporting = library.updateStatus,
                onClick = {
                    if (library.state.displayedCategories.size > 1) {
                        library.panel = TvMangaLibraryPanel.Update
                    } else {
                        library.update(null)
                    }
                },
            )
        }
        if (library.state.displayedCategories.any { library.state.getItemsForCategory(it).isNotEmpty() }) {
            item(key = "random") {
                TvPanelRow(
                    label = stringResource(MR.strings.action_open_random_manga),
                    selected = false,
                    onClick = {
                        close()
                        library.openRandom()
                    },
                )
            }
        }
    }
}

@Composable
private fun ActionsPanel(library: TvMangaLibrary, item: LibraryItem, close: () -> Unit) {
    val manga = item.libraryManga.manga
    val hasCategories = library.state.libraryData.categories.any { !it.isSystemCategory }
    TvChoicePanel(
        title = manga.title,
        choices = listOfNotNull(
            "continue" to stringResource(MR.strings.library_section_continue),
            "read" to stringResource(MR.strings.action_mark_as_read),
            "unread" to stringResource(MR.strings.action_mark_as_unread),
            ("download" to stringResource(MR.strings.action_download)).takeIf { !manga.isLocal() },
            ("categories" to stringResource(MR.strings.action_move_category)).takeIf { hasCategories },
            "remove" to stringResource(MR.strings.action_remove),
        ),
        current = null,
        onDismissRequest = close,
    ) { choice ->
        when (choice) {
            "continue" -> {
                close()
                library.continueReading(item)
            }
            "read", "unread" -> {
                close()
                library.onItem(item) { markReadSelection(choice == "read") }
            }
            "download" -> library.panel = TvMangaLibraryPanel.Download(item)
            "categories" -> library.panel = TvMangaLibraryPanel.Categories(item)
            "remove" -> library.panel = TvMangaLibraryPanel.Remove(item)
        }
    }
}

@Composable
private fun CategoriesPanel(library: TvMangaLibrary, item: LibraryItem, close: () -> Unit) {
    // Default and smart categories aren't picked: the first is having none, the others fill themselves.
    val categories = library.state.libraryData.categories.filter { !it.isSystemCategory }
    var checked by remember(item.id) { mutableStateOf(item.libraryManga.categories.toSet()) }
    TvTogglePanel(
        title = stringResource(MR.strings.action_move_category),
        toggles = categories.map { category ->
            TvToggle(
                key = category.id.toString(),
                label = category.name,
                state = if (category.id in checked) TvToggleState.On else TvToggleState.Off,
                onClick = { checked = if (category.id in checked) checked - category.id else checked + category.id },
            )
        },
        onDismissRequest = close,
        actions = listOf(
            stringResource(MR.strings.action_ok) to {
                close()
                val ids = categories.map { it.id }
                library.viewModel.setMangaCategories(
                    listOf(item.libraryManga.manga),
                    addCategories = ids.filter { it in checked },
                    removeCategories = ids.filterNot { it in checked },
                )
            },
        ),
    )
}

@Composable
private fun RemovePanel(library: TvMangaLibrary, item: LibraryItem, close: () -> Unit) {
    val manga = item.libraryManga.manga
    // Ticked to start with: it is what Remove on a library card is for, and an empty Remove did nothing.
    var fromLibrary by remember(item.id) { mutableStateOf(true) }
    var chapters by remember(item.id) { mutableStateOf(false) }
    TvTogglePanel(
        title = manga.title,
        toggles = listOfNotNull(
            TvToggle(
                "library",
                stringResource(MR.strings.manga_from_library),
                if (fromLibrary) TvToggleState.On else TvToggleState.Off,
            ) { fromLibrary = !fromLibrary },
            TvToggle(
                "chapters",
                stringResource(MR.strings.downloaded_chapters),
                if (chapters) TvToggleState.On else TvToggleState.Off,
            ) { chapters = !chapters }.takeIf { !manga.isLocal() },
        ),
        onDismissRequest = close,
        actions = listOf(
            stringResource(MR.strings.action_remove) to {
                if (fromLibrary || chapters) {
                    close()
                    library.viewModel.removeMangas(listOf(manga), fromLibrary, chapters)
                }
            },
        ),
    )
}

@Composable
private fun SortPanel(library: TvMangaLibrary, close: () -> Unit) {
    val settings = metroViewModel<LibrarySettingsViewModel>()
    val trackers by settings.trackersFlow.collectAsStateWithLifecycle()
    val category = library.state.activeCategory
    val sort = category.sort
    val options = sortOptions(trackers = trackers.isNotEmpty())
    val reverse = "reverse"
    TvChoicePanel(
        title = stringResource(MR.strings.action_sort),
        choices = options.map { (label, type) -> type.toString() to stringResource(label) } +
            listOfNotNull(
                (reverse to stringResource(MR.strings.tvui_sort_reverse)).takeIf {
                    sort.type != LibrarySort.Type.Random
                },
            ),
        current = sort.type.toString(),
        onDismissRequest = close,
    ) { picked ->
        close()
        val type = options.firstOrNull { it.second.toString() == picked }?.second ?: sort.type
        val direction = when {
            type == LibrarySort.Type.Random -> LibrarySort.Direction.Ascending
            picked == reverse && sort.isAscending -> LibrarySort.Direction.Descending
            picked == reverse -> LibrarySort.Direction.Ascending
            else -> sort.direction
        }
        settings.setSort(category, type, direction)
    }
}

@Composable
private fun FilterPanel(close: () -> Unit) {
    val settings = metroViewModel<LibrarySettingsViewModel>()
    val preferences = settings.libraryPreferences
    val downloadedOnly by settings.preferences.downloadedOnly.collectAsState()
    val restrictions by preferences.autoUpdateMangaRestrictions.collectAsState()
    val trackers by settings.trackersFlow.collectAsStateWithLifecycle()
    val downloaded by preferences.filterDownloaded.collectAsState()
    val unread by preferences.filterUnread.collectAsState()
    val started by preferences.filterStarted.collectAsState()
    val bookmarked by preferences.filterBookmarked.collectAsState()
    val completed by preferences.filterCompleted.collectAsState()
    val stalled by settings.extrasPreferences.filterStalled.collectAsState()
    val interval by preferences.filterIntervalCustom.collectAsState()
    val trackerStates = trackers.map { tracker ->
        key(tracker.id) { preferences.filterTracking(tracker.id.toInt()).collectAsState().value }
    }
    val trackedLabel = stringResource(MR.strings.action_filter_tracked)
    TvTogglePanel(
        title = stringResource(MR.strings.action_filter),
        toggles = listOfNotNull(
            // "Downloaded only" in More forces this filter on, as on the phone.
            TvToggle(
                "downloaded",
                stringResource(MR.strings.label_downloaded),
                (if (downloadedOnly) TriState.ENABLED_IS else downloaded).toToggleState(),
                enabled = !downloadedOnly,
            ) { settings.toggleFilter(LibraryPreferences::filterDownloaded) },
            TvToggle("unread", stringResource(MR.strings.action_filter_unread), unread.toToggleState()) {
                settings.toggleFilter(LibraryPreferences::filterUnread)
            },
            TvToggle("started", stringResource(MR.strings.label_started), started.toToggleState()) {
                settings.toggleFilter(LibraryPreferences::filterStarted)
            },
            TvToggle("bookmarked", stringResource(MR.strings.action_filter_bookmarked), bookmarked.toToggleState()) {
                settings.toggleFilter(LibraryPreferences::filterBookmarked)
            },
            TvToggle("completed", stringResource(MR.strings.completed), completed.toToggleState()) {
                settings.toggleFilter(LibraryPreferences::filterCompleted)
            },
            TvToggle("stalled", stringResource(MR.strings.library_filter_stalled), stalled.toToggleState()) {
                settings.toggleFilterStalled()
            },
            TvToggle(
                "interval",
                stringResource(MR.strings.action_filter_interval_custom),
                interval.toToggleState(),
            ) { settings.toggleFilter(LibraryPreferences::filterIntervalCustom) }
                .takeIf { LibraryPreferences.MANGA_OUTSIDE_RELEASE_PERIOD in restrictions },
        ) + trackers.mapIndexed { index, tracker ->
            TvToggle(
                "tracker:${tracker.id}",
                if (trackers.size == 1) trackedLabel else "$trackedLabel: ${tracker.name}",
                trackerStates[index].toToggleState(),
            ) { settings.toggleTracker(tracker.id.toInt()) }
        },
        onDismissRequest = close,
    )
}

/**
 * Opens a history entry where reading goes on: its chapter, or the next one once that is read, as History does on
 * the phone. With nothing left to read, the title's page opens instead of the phone's snackbar.
 */
@Composable
internal fun rememberTvResume(viewModel: HistoryViewModel): (mangaId: Long, chapterId: Long) -> Unit {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    var pending by remember { mutableStateOf<Long?>(null) }
    LaunchedEffect(viewModel) {
        viewModel.events.collect { event ->
            if (event !is HistoryViewModel.Event.OpenChapter) return@collect
            val chapter = event.chapter
            if (chapter != null) {
                context.startActivity(ReaderActivity.newIntent(context, chapter.mangaId, chapter.id))
            } else {
                pending?.let { navigator.push(TvMangaDetailScreen(it)) }
            }
        }
    }
    return { mangaId, chapterId ->
        pending = mangaId
        viewModel.getNextChapterForManga(mangaId, chapterId)
    }
}

/** "Chapter 12", for a history entry with a number. */
internal fun Context.chapterLabel(history: HistoryWithRelations): String? =
    history.chapterNumber.takeIf { it > -1 }
        ?.let { this.stringResource(MR.strings.display_mode_chapter, formatChapterNumber(it)) }

/**
 * Continue reading: the series last read, most recent first, from the reading history. OK reads on from where the
 * user left off; a long press or MENU offers the title's page and taking it off the row.
 */
@Composable
fun rememberTvContinueReading(): List<TvItem> {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val viewModel = metroViewModel<HistoryViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val resume = rememberTvResume(viewModel)
    var acting by remember { mutableStateOf<HistoryWithRelations?>(null) }
    acting?.let { history ->
        TvChoicePanel(
            title = history.title,
            choices = listOf(
                "open" to stringResource(MR.strings.tvui_title_page),
                "remove" to stringResource(MR.strings.tvui_continue_reading_remove),
            ),
            current = null,
            onDismissRequest = { acting = null },
        ) { choice ->
            acting = null
            when (choice) {
                "open" -> navigator.push(TvMangaDetailScreen(history.mangaId))
                // All of the series: the row shows its latest chapter, and the one before would take its place.
                "remove" -> viewModel.removeAllFromHistory(history.mangaId)
            }
        }
    }
    return remember(state.list) {
        state.list.orEmpty().filterIsInstance<HistoryUiModel.Item>().take(CONTINUE_LIMIT).map { (history) ->
            TvItem(
                key = "reading:${history.mangaId}",
                title = history.title,
                image = history.coverData,
                accent = TvAccents.Manga,
                badge = context.chapterLabel(history),
                onLongClick = { acting = history },
                onClick = { resume(history.mangaId, history.chapterId) },
            )
        }
    }
}

/**
 * Updates: the series with new chapters, most recent first, one card each, from the phone's Updates (and its filters).
 * OK opens the oldest unread new chapter (else the newest); a long press or MENU the title's page.
 */
@Composable
fun rememberTvMangaUpdates(): List<TvItem> {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val viewModel = metroViewModel<UpdatesViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    return remember(state.items) {
        state.items.groupBy { it.update.mangaId }.values.take(UPDATES_LIMIT).map { group ->
            val latest = group.first().update
            val target = group.lastOrNull { !it.update.read }?.update ?: latest
            TvItem(
                key = "update:${latest.mangaId}",
                title = latest.mangaTitle,
                image = latest.coverData,
                accent = TvAccents.Manga,
                badge = target.chapterName,
                onLongClick = { navigator.push(TvMangaDetailScreen(latest.mangaId)) },
                onClick = {
                    context.startActivity(ReaderActivity.newIntent(context, target.mangaId, target.chapterId))
                },
            )
        }
    }
}

private const val CONTINUE_LIMIT = 20
private const val UPDATES_LIMIT = 30
