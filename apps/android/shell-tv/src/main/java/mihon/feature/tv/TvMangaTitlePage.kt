package mihon.feature.tv

import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.FilterChip
import androidx.tv.material3.FilterChipDefaults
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
import eu.kanade.tachiyomi.data.download.model.Download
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
import mihon.feature.recommendations.RecommendationsState
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.FilterList
import mihon.icons.materialsymbols.rounded.MoreHoriz
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.Sync
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.core.common.preference.toggle
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvRow
import tachiyomi.source.local.isLocal
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.YorinFocusTokens
import yorin.navigation.Route
import yorin.navigation.SettingsSection
import yorin.shell.tv.TvUtilityHostScreen
import kotlin.time.Clock

private enum class TitlePagePanel {
    Download,
    Filter,
    Scanlators,
    Sort,
    SetAsDefault,
    More,
    Score,
    TopLists,
}

/** A manga's page on TV, made for the remote. */
@Composable
fun TvMangaTitlePage(
    viewModel: MangaViewModel,
    state: MangaViewModel.State.Success,
    onRead: (Chapter?) -> Unit,
    onChapterClick: (Chapter) -> Unit,
    onOpenPage: (chapterId: Long, page: Int) -> Unit,
    onWebView: (() -> Unit)?,
    onSuggest: (() -> Unit)?,
) {
    TvTheme {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val manga = state.manga
        val nextChapter = remember(state) { viewModel.getNextUnreadChapter() }
        val cover = remember(manga.id, manga.thumbnailUrl, manga.coverLastModified) { manga.asMangaCover() }
        val backdropItem = remember(cover, manga.title) { TvItem("manga-backdrop", manga.title, cover, onClick = {}) }
        val chapters = state.processedChapters
        // All read, the main button reads again from the first chapter shown: greyed out, it left the remote starting
        // on Add to library.
        val firstChapter = remember(chapters) {
            (if (manga.sortDescending()) chapters.lastOrNull() else chapters.firstOrNull())?.chapter
        }
        val readTarget = nextChapter ?: firstChapter
        val unreadCount = remember(chapters) { chapters.count { !it.chapter.read } }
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
            state.sourceName.takeIf { it.isNotBlank() },
            nextUpdate,
        ).joinToString("  ·  ")
        val genres = manga.genre.orEmpty().map { it.trim() }.filter { it.isNotEmpty() }
        val descending = manga.sortDescending()
        val fetchError by viewModel.tvFetchError.collectAsStateWithLifecycle()

        val extras = assistedMetroViewModel<MangaExtrasViewModel, MangaExtrasViewModel.Factory> { create(manga.id) }
        val extrasState by extras.state.collectAsStateWithLifecycle()
        val recommended by extras.recommended.collectAsStateWithLifecycle()
        val showMoreLikeThis by extras.showMoreLikeThis.collectAsState()
        val showPersonalBox by extras.showPersonalBox.collectAsState()
        val moreLikeThisExpanded by extras.moreLikeThisExpanded.collectAsState()
        val showEnglishTitles by extras.showEnglishTitles.collectAsState()
        val bookmarks = extrasState?.bookmarks.orEmpty()

        val listState = rememberLazyListState()
        val scope = rememberCoroutineScope()
        val readFocus = remember { FocusRequester() }
        val libraryFocus = remember { FocusRequester() }
        // A focused chapter row that disappears (read under the Unread filter, download deleted) hands focus to the
        // row taking its place, not the top button. Arrows forget it, so the buttons only get it then if a row went.
        val chapterFocus = remember { FocusRequester() }
        var lastChapter by remember { mutableIntStateOf(-1) }
        var moved by remember { mutableStateOf(false) }
        var panel by remember { mutableStateOf<TitlePagePanel?>(null) }
        var chapterMenu by remember { mutableStateOf<Long?>(null) }
        var bookmarkMenu by remember { mutableStateOf<PageBookmark?>(null) }

        LaunchedEffect(readTarget != null) {
            if (moved) return@LaunchedEffect
            withFrameNanos {}
            val target = if (readTarget != null) readFocus else libraryFocus
            runCatching { target.requestFocus() }
        }

        TvMangaDialogs(viewModel, state, navigator)

        val closePanel = { panel = null }
        when (panel) {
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
                onDismissRequest = closePanel,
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
                onDismissRequest = closePanel,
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
                panel = null
                if (choice != "cancel") viewModel.setCurrentSettingsAsDefault(applyToExisting = choice == "library")
            }
            TitlePagePanel.More -> TvChoicePanel(
                title = stringResource(MR.strings.label_more),
                choices = buildList {
                    add("refresh" to stringResource(MR.strings.action_webview_refresh))
                    if (manga.favorite) add("categories" to stringResource(MR.strings.action_edit_categories))
                    if (manga.favorite && viewModel.isUpdateIntervalEnabled) {
                        add("interval" to stringResource(MR.strings.pref_library_update_smart_update))
                    }
                    if (state.chapters.any { !it.chapter.read }) {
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

        Box(
            Modifier
                .fillMaxSize()
                .background(TvBackground)
                .onPreviewKeyEvent {
                    if (it.type == KeyEventType.KeyDown) {
                        moved = true
                        when (it.key) {
                            Key.DirectionUp, Key.DirectionDown, Key.DirectionLeft, Key.DirectionRight -> {
                                lastChapter = -1
                            }
                        }
                    }
                    false
                }
                .tvKeepFocus(readFocus, libraryFocus),
        ) {
            TvBackdrop(backdropItem)
            val sidePadding = Modifier.padding(horizontal = YorinFocusTokens.SafeHorizontal)
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxSize()
                    .focusGroup(),
                contentPadding = PaddingValues(
                    top = YorinFocusTokens.SafeVertical + 12.dp,
                    bottom = YorinFocusTokens.SafeVertical + 24.dp,
                ),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                item(key = "hero") {
                    Row(
                        modifier = sidePadding.fillMaxWidth().padding(bottom = 12.dp),
                        horizontalArrangement = Arrangement.spacedBy(28.dp),
                        verticalAlignment = Alignment.Top,
                    ) {
                        AsyncImage(
                            model = cover,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier
                                .width(172.dp)
                                .aspectRatio(2f / 3f)
                                .clip(RoundedCornerShape(12.dp))
                                .background(MaterialTheme.colorScheme.surfaceVariant),
                        )
                        Column(Modifier.weight(1f).widthIn(max = 760.dp)) {
                            Text(
                                text = manga.title,
                                style = MaterialTheme.typography.displaySmall,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (facts.isNotEmpty()) {
                                Text(
                                    text = facts,
                                    style = MaterialTheme.typography.bodyLarge,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.padding(top = 8.dp),
                                )
                            }
                            if (genres.isNotEmpty()) {
                                TvGenres(
                                    genres = genres,
                                    onSearch = { genre: String ->
                                        navigator.push(
                                            TvMangaBrowseScreen(initialSourceId = manga.source, initialGenre = genre),
                                        )
                                    }.takeIf { state.source is HttpSource },
                                )
                            }
                            TvDescription(manga.title, manga.description.orEmpty(), manga.notes)
                        }
                    }
                }

                item(key = "actions") {
                    FlowRow(
                        modifier = sidePadding
                            .fillMaxWidth()
                            .padding(bottom = 16.dp)
                            .tvRow()
                            .focusRestorer()
                            .onFocusChanged {
                                if (!it.hasFocus) return@onFocusChanged
                                scope.launch {
                                    if (lastChapter >= 0) {
                                        withFrameNanos {}
                                        if (chapterFocus.requestFocus()) return@launch
                                        lastChapter = -1
                                    }
                                    listState.animateScrollToItem(0)
                                }
                            },
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        TvButton(
                            label = stringResource(
                                when {
                                    nextChapter == null && readTarget != null -> MR.strings.tvui_read_again
                                    hasStarted -> MR.strings.action_resume
                                    else -> MR.strings.action_start
                                },
                            ),
                            icon = MaterialSymbols.RoundedFilled.PlayArrow,
                            onClick = { onRead(readTarget) },
                            enabled = readTarget != null,
                            accent = TvAccents.Manga,
                            modifier = Modifier.focusRequester(readFocus),
                        )
                        TvButton(
                            label = stringResource(
                                if (manga.favorite) MR.strings.in_library else MR.strings.add_to_library,
                            ),
                            icon = if (manga.favorite) MaterialSymbols.Rounded.Check else MaterialSymbols.Rounded.Add,
                            onClick = {
                                if (manga.favorite) {
                                    viewModel.showRemoveFromLibraryDialog()
                                } else {
                                    viewModel.toggleFavorite()
                                }
                            },
                            modifier = Modifier.focusRequester(libraryFocus),
                        )
                        if (canDownload) {
                            TvButton(
                                label = stringResource(MR.strings.manga_download),
                                icon = MaterialSymbols.Rounded.Download,
                                onClick = { panel = TitlePagePanel.Download },
                            )
                        }
                        TvButton(
                            label = if (state.trackingCount == 0) {
                                stringResource(MR.strings.manga_tracking_tab)
                            } else {
                                pluralStringResource(MR.plurals.num_trackers, state.trackingCount, state.trackingCount)
                            },
                            icon = if (state.trackingCount == 0) {
                                MaterialSymbols.Rounded.Sync
                            } else {
                                MaterialSymbols.Rounded.Check
                            },
                            onClick = {
                                if (state.hasLoggedInTrackers) {
                                    viewModel.showTrackDialog()
                                } else {
                                    appNavigator.push(Route.Settings(SettingsSection.TRACKING))
                                }
                            },
                        )
                        TvButton(
                            label = stringResource(MR.strings.label_more),
                            icon = MaterialSymbols.Rounded.MoreHoriz,
                            onClick = { panel = TitlePagePanel.More },
                        )
                    }
                }

                fetchError?.let { error ->
                    item(key = "error") {
                        TvFetchError(
                            message = error,
                            onRetry = { if (!state.isRefreshingData) viewModel.fetchAllFromSource() },
                            onWebView = onWebView,
                            modifier = sidePadding.padding(bottom = 12.dp),
                        )
                    }
                }

                if (showMoreLikeThis && !manga.isLocal()) {
                    item(key = "more-like-this") {
                        LaunchedEffect(moreLikeThisExpanded) {
                            if (moreLikeThisExpanded) extras.loadRecommendations()
                        }
                        TvMoreLikeThis(
                            state = recommended,
                            expanded = moreLikeThisExpanded,
                            showEnglishTitles = showEnglishTitles,
                            onExpand = { extras.moreLikeThisExpanded.toggle() },
                            onRetry = extras::loadRecommendations,
                            onSearch = { appNavigator.push(Route.GlobalSearch(it)) },
                        )
                    }
                }

                if (bookmarks.isNotEmpty()) {
                    item(key = "bookmarks-header") {
                        Text(
                            text = stringResource(MR.strings.page_bookmarks),
                            style = MaterialTheme.typography.titleLarge,
                            modifier = sidePadding.padding(top = 12.dp, bottom = 6.dp),
                        )
                    }
                    items(
                        bookmarks,
                        key = { "bookmark:${it.bookmark.chapterUrl}:${it.bookmark.page}:${it.bookmark.createdAt}" },
                    ) { item ->
                        TvPageBookmarkRow(
                            item = item,
                            onClick = { item.chapterId?.let { onOpenPage(it, item.bookmark.page) } },
                            onMenu = { bookmarkMenu = item.bookmark },
                            modifier = sidePadding,
                        )
                    }
                }

                item(key = "chapters-header") {
                    Column(sidePadding.fillMaxWidth().padding(top = 12.dp, bottom = 6.dp)) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            Text(
                                text = "${stringResource(MR.strings.chapters)} (${chapters.size})",
                                style = MaterialTheme.typography.titleLarge,
                            )
                            Text(
                                text = listOfNotNull(
                                    stringResource(MR.strings.chapters_unread_count, unreadCount).takeIf {
                                        unreadCount > 0
                                    },
                                    state.missingChapterCount.takeIf { it > 0 }?.let {
                                        pluralStringResource(MR.plurals.missing_chapters, it, it)
                                    },
                                    stringResource(MR.strings.loading).takeIf { state.isRefreshingData },
                                ).joinToString("  ·  "),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f),
                            )
                            TvButton(
                                label = stringResource(MR.strings.action_filter),
                                icon = MaterialSymbols.Rounded.FilterList,
                                onClick = { panel = TitlePagePanel.Filter },
                                accent = TvAccents.Manga.takeIf { state.filterActive },
                            )
                            TvButton(
                                label = stringResource(
                                    TvChapterSortModes.firstOrNull { it.first == manga.sorting }?.second
                                        ?: MR.strings.action_sort,
                                ),
                                icon = if (descending) {
                                    MaterialSymbols.Rounded.ArrowDownward
                                } else {
                                    MaterialSymbols.Rounded.ArrowUpward
                                },
                                onClick = { panel = TitlePagePanel.Sort },
                            )
                        }
                        if (chapters.isNotEmpty()) {
                            Text(
                                text = stringResource(MR.strings.tvui_manga_menu_hint),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(top = 6.dp),
                            )
                        }
                    }
                }

                if (chapters.isEmpty()) {
                    item(key = "chapters-empty") {
                        Text(
                            text = stringResource(
                                if (state.isRefreshingData) MR.strings.loading else MR.strings.no_chapters_error,
                            ),
                            style = MaterialTheme.typography.bodyLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = sidePadding.padding(top = 12.dp),
                        )
                    }
                } else {
                    val list = state.chapterListItems
                    val chapterTarget = if (lastChapter < 0) {
                        -1
                    } else {
                        val from = lastChapter.coerceAtMost(list.lastIndex)
                        (from..list.lastIndex).firstOrNull { list[it] is ChapterList.Item }
                            ?: (from downTo 0).firstOrNull { list[it] is ChapterList.Item }
                            ?: -1
                    }
                    itemsIndexed(
                        list,
                        key = { _, it ->
                            when (it) {
                                is ChapterList.Item -> it.id
                                is ChapterList.MissingCount -> "missing:${it.id}"
                            }
                        },
                    ) { index, item ->
                        when (item) {
                            is ChapterList.Item -> TvChapterRow(
                                item = item,
                                manga = manga,
                                showDownload = canDownload,
                                downloadProgress = { viewModel.getDownloadProgress(item.id) },
                                onClick = { onChapterClick(item.chapter) },
                                onMenu = { chapterMenu = item.id },
                                modifier = sidePadding
                                    .then(
                                        if (index == chapterTarget) {
                                            Modifier.focusRequester(chapterFocus)
                                        } else {
                                            Modifier
                                        },
                                    )
                                    .onFocusChanged { if (it.hasFocus) lastChapter = index },
                            )
                            is ChapterList.MissingCount -> TvMissingChapters(item.count, sidePadding)
                        }
                    }
                }
            }
            TvSnackbarPrompt(
                viewModel.snackbarHostState,
                Modifier.align(Alignment.BottomCenter).padding(bottom = YorinFocusTokens.SafeVertical),
            )
        }
    }
}

/** The genres as chips; OK searches the entry's source for one, when it can be searched. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TvGenres(genres: List<String>, onSearch: ((String) -> Unit)?) {
    if (onSearch == null) {
        Text(
            text = genres.joinToString("  ·  "),
            style = MaterialTheme.typography.bodyMedium,
            color = TvAccents.Manga,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 6.dp),
        )
        return
    }
    FlowRow(
        modifier = Modifier.padding(top = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        genres.forEach { genre ->
            FilterChip(
                selected = false,
                onClick = { onSearch(genre) },
                colors = FilterChipDefaults.colors(
                    contentColor = TvAccents.Manga,
                    focusedContainerColor = MaterialTheme.colorScheme.onSurface,
                    focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
                ),
            ) {
                Text(genre, style = MaterialTheme.typography.labelLarge)
            }
        }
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

/** AniList's "More like this": a button until expanded (the phone's choice too), then a row of posters. */
@Composable
private fun TvMoreLikeThis(
    state: RecommendationsState,
    expanded: Boolean,
    showEnglishTitles: Boolean,
    onExpand: () -> Unit,
    onRetry: () -> Unit,
    onSearch: (String) -> Unit,
) {
    val title = stringResource(MR.strings.more_like_this)
    if (!expanded) {
        TvButton(
            label = title,
            icon = MaterialSymbols.Rounded.ChevronRight,
            onClick = onExpand,
            modifier = Modifier.padding(start = YorinFocusTokens.SafeHorizontal, top = 8.dp),
        )
        return
    }
    when (state) {
        RecommendationsState.Idle, RecommendationsState.Loading -> TvRow(
            TvRowData(key = "more", title = title, items = emptyList(), loading = true),
            onFocus = {},
        )
        is RecommendationsState.Loaded -> TvRow(
            TvRowData(
                key = "more",
                title = title,
                items = state.items.map { item ->
                    val name = if (showEnglishTitles) item.englishTitle ?: item.title else item.title
                    TvItem(key = "rec:${item.title}", title = name, image = item.cover, onClick = { onSearch(name) })
                },
            ),
            onFocus = {},
        )
        RecommendationsState.Empty, RecommendationsState.Failed -> Row(
            Modifier.padding(horizontal = YorinFocusTokens.SafeHorizontal, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            Text(
                stringResource(
                    if (state == RecommendationsState.Empty) {
                        MR.strings.more_like_this_none
                    } else {
                        MR.strings.more_like_this_failed
                    },
                ),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (state == RecommendationsState.Failed) {
                TvButton(stringResource(MR.strings.action_retry), MaterialSymbols.Rounded.Refresh, onRetry)
            }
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
