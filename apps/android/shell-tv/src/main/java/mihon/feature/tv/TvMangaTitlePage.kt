package mihon.feature.tv

import android.text.format.DateUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Icon
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.domain.manga.model.downloadedFilter
import eu.kanade.presentation.manga.DownloadAction
import eu.kanade.presentation.manga.components.ChapterDownloadAction
import eu.kanade.presentation.util.formatChapterNumber
import eu.kanade.tachiyomi.source.isLocalOrStub
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.online.HttpSource
import eu.kanade.tachiyomi.ui.manga.ChapterList
import eu.kanade.tachiyomi.ui.manga.MangaViewModel
import eu.kanade.tachiyomi.ui.manga.notes.MangaNotesScreen
import kotlinx.coroutines.launch
import kotlinx.datetime.TimeZone
import kotlinx.datetime.daysUntil
import mihon.feature.common.utils.seriesKey
import mihon.feature.details.MangaExtrasViewModel
import mihon.feature.migration.config.MigrationConfigScreen
import mihon.feature.pagebookmarks.PageBookmark
import mihon.feature.ratings.PersonalRatings
import mihon.feature.suggestions.SuggestionsSection
import mihon.feature.suggestions.SuggestionsTarget
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredroundedfilled.ViewList
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.MoreHoriz
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.SwapHoriz
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvMenuKey
import tachiyomi.presentation.core.util.tvRow
import tachiyomi.source.local.isLocal
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.YorinFocusTokens
import yorin.navigation.Route
import yorin.navigation.SettingsSection
import yorin.shell.tv.TvUtilityHostScreen
import kotlin.time.Clock

private enum class TitlePagePanel {
    Chapters,
    Genres,
    Download,
    Filter,
    Scanlators,
    Sort,
    SetAsDefault,
    More,
    Score,
    TopLists,
}

@Composable
fun TvMangaTitlePage(
    viewModel: MangaViewModel,
    state: MangaViewModel.State.Success,
    onRead: (Chapter?) -> Unit,
    onChapterClick: (Chapter) -> Unit,
    onOpenPage: (chapterId: Long, page: Int) -> Unit,
    onWebView: (() -> Unit)?,
    onSuggest: (() -> Unit)?,
    onFindElsewhere: () -> Unit,
) {
    TvTheme(accent = TvModeAccents.Manga) {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val manga = state.manga
        val nextChapter = remember(state) { viewModel.getNextUnreadChapter() }
        val cover = remember(manga.id, manga.thumbnailUrl, manga.coverLastModified) { manga.asMangaCover() }
        val chapters = state.processedChapters
        val firstChapter = remember(chapters) {
            (if (manga.sortDescending()) chapters.lastOrNull() else chapters.firstOrNull())?.chapter
        }
        val readTarget = nextChapter ?: firstChapter
        val unreadCount = remember(state.chapters) { state.chapters.count { !it.chapter.read } }
        val hasStarted = remember(state.chapters) {
            state.chapters.any { it.chapter.read || it.chapter.lastPageRead > 0 }
        }
        val canDownload = !state.source.isLocalOrStub()
        val authors = listOfNotNull(
            manga.author?.trim()?.takeIf { it.isNotEmpty() },
            manga.artist?.trim()?.takeIf { it.isNotEmpty() && !it.equals(manga.author?.trim(), ignoreCase = true) },
        ).joinToString(", ")
        val nextUpdateDays = remember(manga.expectedNextUpdate) {
            manga.expectedNextUpdate?.let {
                Clock.System.now().daysUntil(it, TimeZone.currentSystemDefault()).coerceAtLeast(0)
            }
        }
        val nextUpdate = nextUpdateDays?.takeIf { manga.favorite }?.let { days ->
            stringResource(
                MR.strings.tvui_manga_next_update,
                if (days == 0) {
                    stringResource(MR.strings.manga_interval_expected_update_soon)
                } else {
                    pluralStringResource(MR.plurals.day, count = days, days)
                },
            )
        }
        val facts = listOfNotNull(
            authors.takeIf { it.isNotEmpty() },
            mangaStatusLabel(manga.status),
            pluralStringResource(MR.plurals.manga_num_chapters, state.chapters.size, state.chapters.size),
            nextUpdate,
        ).joinToString("  ·  ")
        val genres = manga.genre.orEmpty().map { it.trim() }.filter { it.isNotEmpty() }.distinct()
        val descending = manga.sortDescending()
        val fetchError by viewModel.tvFetchError.collectAsStateWithLifecycle()

        val extras = assistedMetroViewModel<MangaExtrasViewModel, MangaExtrasViewModel.Factory> { create(manga.id) }
        val extrasState by extras.state.collectAsStateWithLifecycle()
        val showPersonalBox by extras.showPersonalBox.collectAsState()
        val bookmarks = extrasState?.bookmarks.orEmpty()

        var panel by remember { mutableStateOf<TitlePagePanel?>(null) }
        var chapterMenu by remember { mutableStateOf<Long?>(null) }
        var bookmarkMenu by remember { mutableStateOf<PageBookmark?>(null) }

        TvMangaDialogs(viewModel, state, navigator)

        val closePanel = { panel = null }
        val showChapters = { panel = TitlePagePanel.Chapters }
        val genreSearch = stringResource(MR.strings.media_details_genres)
        when (panel) {
            TitlePagePanel.Chapters -> TvChaptersSidePanel(
                manga = manga,
                chapters = state.chapterListItems,
                nextChapterId = nextChapter?.id,
                filterActive = state.filterActive,
                canDownload = canDownload,
                downloadProgress = viewModel::getDownloadProgress,
                onFilter = { panel = TitlePagePanel.Filter },
                onSort = { panel = TitlePagePanel.Sort },
                onChapterClick = onChapterClick,
                onMenu = { chapterMenu = it },
                onDismissRequest = closePanel,
            )
            TitlePagePanel.Genres -> TvChoicePanel(
                title = genreSearch,
                choices = genres.map { it to it },
                current = null,
                onDismissRequest = { panel = TitlePagePanel.More },
            ) { genre ->
                panel = null
                navigator.push(TvMangaBrowseScreen(initialSourceId = manga.source, initialGenre = genre))
            }
            TitlePagePanel.Download -> TvChoicePanel(
                title = stringResource(MR.strings.manga_download),
                choices = buildList {
                    listOf(
                        DownloadAction.NEXT_1_CHAPTER to 1,
                        DownloadAction.NEXT_5_CHAPTERS to 5,
                        DownloadAction.NEXT_10_CHAPTERS to 10,
                        DownloadAction.NEXT_25_CHAPTERS to 25,
                    ).forEach { (action, amount) ->
                        add(action.name to pluralStringResource(MR.plurals.download_amount, amount, amount))
                    }
                    add(DownloadAction.UNREAD_CHAPTERS.name to stringResource(MR.strings.download_unread))
                    add(DownloadAction.BOOKMARKED_CHAPTERS.name to stringResource(MR.strings.download_bookmarked))
                    if (state.chapters.any { it.isDownloaded }) {
                        add("delete" to stringResource(MR.strings.delete_downloaded))
                    }
                },
                current = null,
                onDismissRequest = closePanel,
            ) { key ->
                panel = null
                if (key == "delete") {
                    viewModel.showDeleteChapterDialog(state.chapters.filter { it.isDownloaded }.map { it.chapter })
                } else {
                    viewModel.runDownloadAction(DownloadAction.valueOf(key))
                }
            }
            TitlePagePanel.Filter -> TvTogglePanel(
                title = stringResource(MR.strings.action_filter),
                toggles = buildList {
                    // Downloaded only forces this filter, so the phone greys it out.
                    if (!state.downloadedOnly) {
                        val downloaded = manga.downloadedFilter(false)
                        val label = stringResource(MR.strings.label_downloaded)
                        add(
                            TvToggle("downloaded", label, downloaded.toToggleState()) {
                                viewModel.setDownloadedFilter(downloaded.next())
                            },
                        )
                    }
                    add(
                        TvToggle(
                            "unread",
                            stringResource(MR.strings.action_filter_unread),
                            manga.unreadFilter.toToggleState(),
                        ) { viewModel.setUnreadFilter(manga.unreadFilter.next()) },
                    )
                    add(
                        TvToggle(
                            "bookmarked",
                            stringResource(MR.strings.action_filter_bookmarked),
                            manga.bookmarkedFilter.toToggleState(),
                        ) { viewModel.setBookmarkedFilter(manga.bookmarkedFilter.next()) },
                    )
                },
                onDismissRequest = showChapters,
                actions = if (state.availableScanlators.isNotEmpty()) {
                    listOf(stringResource(MR.strings.exclude_scanlators) to { panel = TitlePagePanel.Scanlators })
                } else {
                    emptyList()
                },
            )
            TitlePagePanel.Scanlators -> {
                val excluded = state.excludedScanlators
                val available = remember(state.availableScanlators) {
                    state.availableScanlators.sortedWith(String.CASE_INSENSITIVE_ORDER)
                }
                TvTogglePanel(
                    title = stringResource(MR.strings.exclude_scanlators),
                    toggles = available.map { scanlator ->
                        val isExcluded = scanlator in excluded
                        TvToggle(
                            key = scanlator,
                            label = scanlator,
                            state = if (isExcluded) TvToggleState.Excluded else TvToggleState.Off,
                            onClick = {
                                viewModel.setExcludedScanlators(
                                    if (isExcluded) excluded - scanlator else excluded + scanlator,
                                )
                            },
                        )
                    },
                    onDismissRequest = { panel = TitlePagePanel.Filter },
                    actions = listOf(
                        if (excluded.isEmpty()) {
                            stringResource(MR.strings.action_select_all) to {
                                viewModel.setExcludedScanlators(state.availableScanlators)
                            }
                        } else {
                            stringResource(MR.strings.action_reset) to { viewModel.setExcludedScanlators(emptySet()) }
                        },
                    ),
                )
            }
            TitlePagePanel.Sort -> TvSidePanel(
                title = stringResource(MR.strings.action_sort),
                onDismissRequest = showChapters,
            ) { first ->
                val focusMode = manga.sorting.takeIf { mode -> TvChapterSortModes.any { it.first == mode } }
                    ?: TvChapterSortModes.first().first
                items(TvChapterSortModes, key = { "sort:${it.first}" }) { (mode, label) ->
                    val current = manga.sorting == mode
                    TvPanelRow(
                        label = stringResource(label),
                        selected = current,
                        // As on the phone, the current mode again flips the order.
                        onClick = { viewModel.setSorting(mode) },
                        modifier = if (mode == focusMode) Modifier.focusRequester(first) else Modifier,
                        trailing = when {
                            !current -> null
                            descending -> MaterialSymbols.Rounded.ArrowDownward
                            else -> MaterialSymbols.Rounded.ArrowUpward
                        },
                    )
                }
                item(key = "display") {
                    Text(
                        stringResource(MR.strings.action_display),
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 12.dp, top = 16.dp, bottom = 4.dp),
                    )
                }
                items(
                    listOf(
                        Manga.CHAPTER_DISPLAY_NAME to MR.strings.show_title,
                        Manga.CHAPTER_DISPLAY_NUMBER to MR.strings.show_chapter_number,
                    ),
                    key = { "display:${it.first}" },
                ) { (mode, label) ->
                    val current = manga.displayMode == mode
                    TvPanelRow(
                        label = stringResource(label),
                        selected = current,
                        onClick = { viewModel.setDisplayMode(mode) },
                        trailing = if (current) MaterialSymbols.Rounded.Check else null,
                    )
                }
                item(key = "default") {
                    TvPanelRow(
                        label = stringResource(MR.strings.set_chapter_settings_as_default),
                        selected = false,
                        onClick = { panel = TitlePagePanel.SetAsDefault },
                        modifier = Modifier.padding(top = 16.dp),
                    )
                }
                item(key = "reset") {
                    TvPanelRow(
                        label = stringResource(MR.strings.action_reset),
                        selected = false,
                        onClick = viewModel::resetToDefaultSettings,
                    )
                }
            }
            TitlePagePanel.SetAsDefault -> TvChoicePanel(
                title = stringResource(MR.strings.confirm_set_chapter_settings),
                choices = listOf(
                    "entry" to stringResource(MR.strings.set_chapter_settings_as_default),
                    "library" to stringResource(MR.strings.also_set_chapter_settings_for_library),
                    "cancel" to stringResource(MR.strings.action_cancel),
                ),
                current = null,
                onDismissRequest = { panel = TitlePagePanel.Sort },
            ) { choice ->
                panel = TitlePagePanel.Sort
                if (choice != "cancel") viewModel.setCurrentSettingsAsDefault(applyToExisting = choice == "library")
            }
            TitlePagePanel.More -> TvChoicePanel(
                title = stringResource(MR.strings.label_more),
                choices = buildList {
                    val track = if (state.trackingCount == 0) {
                        stringResource(MR.strings.manga_tracking_tab)
                    } else {
                        pluralStringResource(MR.plurals.num_trackers, state.trackingCount, state.trackingCount)
                    }
                    add("track" to track)
                    add("refresh" to stringResource(MR.strings.action_webview_refresh))
                    if (manga.favorite) add("categories" to stringResource(MR.strings.action_edit_categories))
                    if (manga.favorite && viewModel.isUpdateIntervalEnabled) {
                        add("interval" to stringResource(MR.strings.pref_library_update_smart_update))
                    }
                    if (genres.isNotEmpty() && state.source is HttpSource) add("genres" to genreSearch)
                    if (unreadCount > 0) {
                        add("read_all" to stringResource(MR.strings.novels_mark_all_read))
                    }
                    if (hasStarted) {
                        add("unread_all" to stringResource(MR.strings.action_mark_all_as_unread))
                    }
                    add("notes" to stringResource(MR.strings.action_edit_notes))
                    if (manga.favorite) add("migrate" to stringResource(MR.strings.action_migrate))
                    if (onWebView != null) add("webview" to stringResource(MR.strings.action_open_in_web_view))
                    add("cover" to stringResource(MR.strings.manga_cover))
                    if (onSuggest != null) add("suggest" to stringResource(MR.strings.friends_suggest_to_friend))
                    extrasState?.takeIf { showPersonalBox }?.let { personal ->
                        val score = personal.score?.let { stringResource(MR.strings.personal_score_value, it) }
                            ?: stringResource(MR.strings.personal_score_none)
                        add("score" to "${stringResource(MR.strings.personal_score)}: $score")
                        add(
                            "queue" to stringResource(
                                if (personal.inQueue) MR.strings.binge_queue_remove else MR.strings.binge_queue_add,
                            ),
                        )
                        if (personal.topLists.isNotEmpty()) add("lists" to stringResource(MR.strings.top_lists))
                    }
                },
                current = null,
                onDismissRequest = closePanel,
            ) { choice ->
                panel = null
                when (choice) {
                    "track" -> if (state.hasLoggedInTrackers) {
                        viewModel.showTrackDialog()
                    } else {
                        appNavigator.push(Route.Settings(SettingsSection.TRACKING))
                    }
                    "genres" -> panel = TitlePagePanel.Genres
                    "refresh" -> if (!state.isRefreshingData) viewModel.fetchAllFromSource()
                    "categories" -> viewModel.showChangeCategoryDialog()
                    "interval" -> viewModel.showSetFetchIntervalDialog()
                    "read_all" -> viewModel.markChaptersRead(state.chapters.map { it.chapter }, true)
                    "unread_all" -> viewModel.markChaptersRead(state.chapters.map { it.chapter }, false)
                    "notes" -> navigator.push(TvUtilityHostScreen(MangaNotesScreen(manga = manga)))
                    "migrate" -> navigator.push(TvUtilityHostScreen(MigrationConfigScreen(manga.id)))
                    "webview" -> onWebView?.invoke()
                    "cover" -> viewModel.showCoverDialog()
                    "suggest" -> onSuggest?.invoke()
                    "score" -> panel = TitlePagePanel.Score
                    "queue" -> extras.toggleQueue()
                    "lists" -> panel = TitlePagePanel.TopLists
                }
            }
            TitlePagePanel.Score -> {
                val score = extrasState?.score
                TvChoicePanel(
                    title = stringResource(MR.strings.personal_score),
                    choices = buildList {
                        (PersonalRatings.MIN..PersonalRatings.MAX).forEach {
                            add(it.toString() to stringResource(MR.strings.personal_score_value, it))
                        }
                        if (score != null) add("clear" to stringResource(MR.strings.personal_score_clear))
                    },
                    current = score?.toString(),
                    onDismissRequest = { panel = TitlePagePanel.More },
                ) { choice ->
                    panel = null
                    extras.setScore(choice.toIntOrNull())
                }
            }
            TitlePagePanel.TopLists -> {
                val key = manga.seriesKey
                TvTogglePanel(
                    title = stringResource(MR.strings.top_lists),
                    toggles = extrasState?.topLists.orEmpty().map { list ->
                        TvToggle(
                            key = list.id.toString(),
                            label = list.name,
                            state = if (key in list.entries) TvToggleState.On else TvToggleState.Off,
                            onClick = { extras.toggleTopList(list.id) },
                        )
                    },
                    onDismissRequest = { panel = TitlePagePanel.More },
                )
            }
            null -> Unit
        }

        chapterMenu?.let { id -> state.chapters.firstOrNull { it.id == id } }?.let { item ->
            TvChapterMenu(
                item = item,
                canDownload = canDownload,
                onDismissRequest = { chapterMenu = null },
            ) { choice ->
                chapterMenu = null
                val chapter = item.chapter
                when (choice) {
                    "read" -> onChapterClick(chapter)
                    "mark_read" -> viewModel.markChaptersRead(listOf(chapter), true)
                    "mark_unread" -> viewModel.markChaptersRead(listOf(chapter), false)
                    "prev_read" -> viewModel.markPreviousChapterRead(chapter)
                    "prev_unread" -> viewModel.markPreviousChapterRead(chapter, read = false)
                    "bookmark" -> viewModel.bookmarkChapters(listOf(chapter), !chapter.bookmark)
                    else -> viewModel.runChapterDownloadActions(listOf(item), ChapterDownloadAction.valueOf(choice))
                }
            }
        }

        bookmarkMenu?.let { bookmark ->
            TvChoicePanel(
                title = bookmark.chapterName,
                choices = listOf(
                    "delete" to stringResource(MR.strings.action_delete),
                    "cancel" to stringResource(MR.strings.action_cancel),
                ),
                current = null,
                onDismissRequest = { bookmarkMenu = null },
            ) { choice ->
                bookmarkMenu = null
                if (choice == "delete") extras.removeBookmark(bookmark)
            }
        }

        val action = stringResource(
            when {
                nextChapter == null && readTarget != null -> MR.strings.tvui_read_again
                hasStarted -> MR.strings.browse_continue
                else -> MR.strings.action_start
            },
        )
        val readLabel = if (readTarget != null && readTarget.isRecognizedNumber) {
            val number = stringResource(
                MR.strings.folder_sync_chapter_short,
                formatChapterNumber(readTarget.chapterNumber),
            )
            "$action · $number"
        } else {
            action
        }
        Box(Modifier.fillMaxSize()) {
            TvMangaTitleShowcase(
                title = manga.title,
                cover = cover,
                facts = facts,
                genres = genres,
                description = manga.description.orEmpty(),
                notes = manga.notes,
                sourceName = state.sourceName,
                favorite = manga.favorite,
                readLabel = readLabel,
                canRead = readTarget != null,
                chapters = chapters,
                nextChapterId = nextChapter?.id,
                descending = descending,
                unreadCount = unreadCount,
                totalChapterCount = state.chapters.size,
                refreshing = state.isRefreshingData,
                bookmarks = bookmarks,
                suggestions = if (!manga.isLocal()) {
                    { SuggestionsSection(SuggestionsTarget.Manga(manga.id)) }
                } else {
                    null
                },
                fetchError = fetchError,
                actions = TvMangaTitleActions(
                    onRead = { onRead(readTarget) },
                    onLibrary = {
                        if (manga.favorite) {
                            viewModel.showRemoveFromLibraryDialog()
                        } else {
                            viewModel.toggleFavorite()
                        }
                    },
                    onChapters = showChapters,
                    onDownload = { panel = TitlePagePanel.Download }.takeIf { canDownload },
                    onFindElsewhere = onFindElsewhere,
                    onMore = { panel = TitlePagePanel.More },
                    onChapterClick = onChapterClick,
                    onChapterMenu = { chapterMenu = it },
                    onOpenPage = onOpenPage,
                    onBookmarkMenu = { bookmarkMenu = it },
                    onRetry = { if (!state.isRefreshingData) viewModel.fetchAllFromSource() },
                    onWebView = onWebView,
                ),
            )
            TvSnackbarPrompt(
                viewModel.snackbarHostState,
                Modifier.align(Alignment.BottomCenter).padding(bottom = YorinFocusTokens.SafeVertical),
            )
        }
    }
}

internal class TvMangaTitleActions(
    val onRead: () -> Unit = {},
    val onLibrary: () -> Unit = {},
    val onChapters: () -> Unit = {},
    val onDownload: (() -> Unit)? = null,
    val onFindElsewhere: () -> Unit = {},
    val onMore: () -> Unit = {},
    val onChapterClick: (Chapter) -> Unit = {},
    val onChapterMenu: (Long) -> Unit = {},
    val onOpenPage: (Long, Int) -> Unit = { _, _ -> },
    val onBookmarkMenu: (PageBookmark) -> Unit = {},
    val onRetry: () -> Unit = {},
    val onWebView: (() -> Unit)? = null,
)

@Composable
internal fun TvMangaTitleShowcase(
    title: String,
    cover: Any?,
    facts: String,
    genres: List<String>,
    description: String,
    notes: String,
    sourceName: String,
    favorite: Boolean,
    readLabel: String,
    chapters: List<ChapterList.Item>,
    unreadCount: Int,
    totalChapterCount: Int,
    bookmarks: List<MangaExtrasViewModel.Bookmark> = emptyList(),
    suggestions: (@Composable () -> Unit)? = null,
    nextChapterId: Long? = null,
    descending: Boolean = false,
    canRead: Boolean = chapters.isNotEmpty(),
    refreshing: Boolean = false,
    fetchError: String? = null,
    actions: TvMangaTitleActions = TvMangaTitleActions(),
) {
    var section by remember(title) { mutableStateOf(MangaTab.Chapters) }
    val backdrop = remember(title, cover) { TvItem("manga-backdrop", title, cover, onClick = {}) }
    val readFocus = remember { FocusRequester() }
    val libraryFocus = remember { FocusRequester() }
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    var moved by remember { mutableStateOf(false) }
    LaunchedEffect(canRead) {
        withFrameNanos {}
        if (!moved) {
            (if (canRead) readFocus else libraryFocus).requestFocus()
            scroll.scrollTo(0)
        }
    }

    Box(
        Modifier
            .fillMaxSize()
            .background(TvPalette.Ground)
            .onPreviewKeyEvent {
                if (it.type == KeyEventType.KeyDown) moved = true
                false
            }
            .tvKeepFocus(readFocus, libraryFocus),
    ) {
        TvBackdrop(backdrop)
        val safe = YorinFocusTokens.SafeHorizontal
        val sidePadding = Modifier.padding(horizontal = safe)
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(scroll)
                .padding(vertical = YorinFocusTokens.SafeVertical),
        ) {
            Row(
                modifier = sidePadding.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f, fill = false).widthIn(max = TvDimens.TitleTextWidth)) {
                    if (sourceName.isNotBlank()) {
                        Text(
                            sourceName.uppercase(),
                            style = TvEyebrow,
                            color = TvModeAccents.Manga,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(bottom = 8.dp),
                        )
                    }
                    Text(
                        title,
                        style = TvType.Display,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (facts.isNotBlank()) {
                        Text(
                            facts,
                            style = TvType.Body,
                            color = TvPalette.TextSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 8.dp),
                        )
                    }
                    if (genres.isNotEmpty()) {
                        Text(
                            genres.take(4).joinToString("  ·  "),
                            style = TvType.Caption,
                            color = TvModeAccents.Manga,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 4.dp),
                        )
                    }
                    TvDescription(title, description, notes, maxLines = 3)
                }
                val shape = RoundedCornerShape(14.dp)
                AsyncImage(
                    model = cover,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .width(156.dp)
                        .aspectRatio(2f / 3f)
                        .shadow(18.dp, shape)
                        .border(1.dp, Color.White.copy(alpha = 0.14f), shape)
                        .clip(shape)
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                )
            }
            FlowRow(
                modifier = sidePadding
                    .fillMaxWidth()
                    .padding(vertical = 24.dp)
                    .onFocusChanged { if (it.hasFocus) scope.launch { scroll.animateScrollTo(0) } }
                    .tvRow()
                    .focusRestorer()
                    .focusGroup(),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                TvPillButton(
                    label = readLabel,
                    icon = MaterialSymbols.RoundedFilled.PlayArrow,
                    onClick = actions.onRead,
                    enabled = canRead,
                    primary = true,
                    modifier = Modifier.focusRequester(readFocus),
                )
                TvPillButton(
                    label = stringResource(if (favorite) MR.strings.in_library else MR.strings.add_to_library),
                    icon = if (favorite) MaterialSymbols.Rounded.Check else MaterialSymbols.Rounded.Add,
                    onClick = actions.onLibrary,
                    modifier = Modifier.focusRequester(libraryFocus),
                )
                TvPillButton(
                    label = "${stringResource(MR.strings.chapters)} ($totalChapterCount)",
                    icon = MaterialSymbols.AutoMirroredRoundedFilled.ViewList,
                    onClick = actions.onChapters,
                )
                actions.onDownload?.let {
                    TvCircleIconButton(MaterialSymbols.Rounded.Download, stringResource(MR.strings.manga_download), it)
                }
                TvCircleIconButton(
                    MaterialSymbols.Rounded.SwapHoriz,
                    stringResource(MR.strings.continue_on_missing_find),
                    actions.onFindElsewhere,
                )
                TvCircleIconButton(
                    MaterialSymbols.Rounded.MoreHoriz,
                    stringResource(MR.strings.label_more),
                    actions.onMore,
                )
            }
            if (fetchError != null) {
                TvFetchError(fetchError, actions.onRetry, actions.onWebView, sidePadding.padding(bottom = 16.dp))
            }
            val chaptersLabel = stringResource(MR.strings.chapters)
            val similar = stringResource(MR.strings.tvui_tab_more_like_this)
            val details = stringResource(MR.strings.tvui_tab_details)
            val summary = listOfNotNull(
                stringResource(MR.strings.chapters_unread_count, unreadCount),
                stringResource(MR.strings.loading).takeIf { refreshing },
            ).joinToString(" · ")
            TvTitleTabs(
                listOf(
                    TvTitleTab(chaptersLabel, section == MangaTab.Chapters) { section = MangaTab.Chapters },
                    TvTitleTab(similar, section == MangaTab.Similar) { section = MangaTab.Similar },
                    TvTitleTab(details, section == MangaTab.Details) { section = MangaTab.Details },
                ),
                summary,
            )
            when (section) {
                MangaTab.Chapters -> {
                    if (chapters.isNotEmpty()) {
                        val next = chapters.indexOfFirst { it.id == nextChapterId }.coerceAtLeast(0)
                        val list = rememberLazyListState(initialFirstVisibleItemIndex = next)
                        LaunchedEffect(nextChapterId, descending) { list.scrollToItem(next) }
                        LazyRow(
                            state = list,
                            modifier = Modifier.tvRow().focusRestorer(),
                            contentPadding = PaddingValues(horizontal = safe, vertical = 14.dp),
                            horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
                        ) {
                            items(chapters, key = { it.id }) { item -> TitleChapterCard(item, actions) }
                        }
                    } else if (!refreshing) {
                        Text(stringResource(MR.strings.no_chapters_error), modifier = sidePadding)
                    }
                }
                MangaTab.Similar -> if (suggestions != null) suggestions() else TvTitleEmpty()
                MangaTab.Details -> {
                    val rows = listOf(
                        details to facts,
                        stringResource(MR.strings.media_details_source) to sourceName,
                        stringResource(MR.strings.media_details_genres) to genres.joinToString(", "),
                        chaptersLabel to totalChapterCount.toString(),
                        stringResource(MR.strings.action_notes) to notes,
                    )
                    TvDetailsRow(rows.filter { it.second.isNotBlank() })
                }
            }
            if (section == MangaTab.Chapters && bookmarks.isNotEmpty()) {
                Text(
                    stringResource(MR.strings.page_bookmarks),
                    style = MaterialTheme.typography.titleLarge,
                    modifier = sidePadding,
                )
                LazyRow(
                    modifier = Modifier.tvRow().focusRestorer(),
                    contentPadding = PaddingValues(start = safe, end = safe + 16.dp, top = 24.dp, bottom = 28.dp),
                    horizontalArrangement = Arrangement.spacedBy(20.dp),
                ) {
                    items(
                        bookmarks,
                        key = { "bookmark:${it.bookmark.chapterUrl}:${it.bookmark.page}:${it.bookmark.createdAt}" },
                    ) { item ->
                        TvPageBookmarkRow(
                            item = item,
                            enabled = item.chapterId != null,
                            onClick = { item.chapterId?.let { actions.onOpenPage(it, item.bookmark.page) } },
                            onMenu = { actions.onBookmarkMenu(item.bookmark) },
                            modifier = Modifier.width(264.dp),
                        )
                    }
                }
            }
        }
    }
}

private enum class MangaTab { Chapters, Similar, Details }

@Composable
private fun TitleChapterCard(item: ChapterList.Item, actions: TvMangaTitleActions) {
    val chapter = item.chapter
    val date = remember(chapter.dateUpload) {
        chapter.dateUpload?.let { DateUtils.getRelativeTimeSpanString(it.toEpochMilliseconds()).toString() }
    }
    val started = !chapter.read && chapter.lastPageRead > 0
    val menu = { actions.onChapterMenu(item.id) }
    var focused by remember { mutableStateOf(false) }
    Box(
        Modifier.size(244.dp, 118.dp)
            .onFocusChanged { focused = it.isFocused }
            .tvFocusGapRing(focused)
            .clip(RoundedCornerShape(12.dp))
            .background(if (focused) TvPalette.CardElevated else TvPalette.CardSurface)
            .tvMenuKey(menu)
            .combinedClickable(onLongClick = menu, onClick = { actions.onChapterClick(chapter) }),
    ) {
        Column(
            Modifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                val label = if (chapter.isRecognizedNumber) {
                    stringResource(MR.strings.folder_sync_chapter_short, formatChapterNumber(chapter.chapterNumber))
                } else {
                    stringResource(MR.strings.cards_chapter)
                }
                Text(
                    label,
                    style = TvType.Label,
                    color = if (chapter.read) TvPalette.TextSecondary else TvModeAccents.Manga,
                    maxLines = 1,
                    modifier = Modifier.weight(1f),
                )
                if (started) {
                    Text(stringResource(MR.strings.chapter_progress, chapter.lastPageRead + 1), style = TvType.Caption)
                }
                if (chapter.bookmark) {
                    Icon(MaterialSymbols.RoundedFilled.Bookmark, null, Modifier.size(18.dp), tint = TvModeAccents.Manga)
                }
                if (item.isDownloaded) Icon(MaterialSymbols.Rounded.Download, null, Modifier.size(18.dp))
                if (chapter.read) Icon(MaterialSymbols.Rounded.Check, null, Modifier.size(18.dp))
            }
            Text(
                chapter.name,
                style = TvType.CardTitle,
                color = if (chapter.read) TvPalette.TextSecondary else TvPalette.TextPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                listOfNotNull(date, chapter.scanlator?.trim()?.ifEmpty { null }).joinToString(" · "),
                style = TvType.Caption,
                color = TvPalette.TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (started) TvProgressBar(1f, TvModeAccents.Manga)
    }
}

/** Why the last fetch failed, with Retry and, for Cloudflare and the like, WebView. */
@Composable
private fun TvFetchError(message: String, onRetry: () -> Unit, onWebView: (() -> Unit)?, modifier: Modifier) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.error.copy(alpha = 0.18f), RoundedCornerShape(12.dp))
            .padding(16.dp)
            .focusRestorer(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(MaterialSymbols.Rounded.Error, contentDescription = null, tint = MaterialTheme.colorScheme.error)
        Text(
            text = message,
            style = MaterialTheme.typography.bodyLarge,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        TvButton(stringResource(MR.strings.action_retry), MaterialSymbols.Rounded.Refresh, onRetry)
        if (onWebView != null) {
            TvButton(stringResource(MR.strings.action_open_in_web_view), MaterialSymbols.Rounded.Public, onWebView)
        }
    }
}

@Composable
private fun mangaStatusLabel(status: Long): String = when (status) {
    SManga.ONGOING.toLong() -> stringResource(MR.strings.ongoing)
    SManga.COMPLETED.toLong() -> stringResource(MR.strings.completed)
    SManga.LICENSED.toLong() -> stringResource(MR.strings.licensed)
    SManga.PUBLISHING_FINISHED.toLong() -> stringResource(MR.strings.publishing_finished)
    SManga.CANCELLED.toLong() -> stringResource(MR.strings.cancelled)
    SManga.ON_HIATUS.toLong() -> stringResource(MR.strings.on_hiatus)
    else -> stringResource(MR.strings.unknown)
}
