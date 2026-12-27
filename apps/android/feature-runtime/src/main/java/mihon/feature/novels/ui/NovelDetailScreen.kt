package mihon.feature.novels.ui

import android.content.ActivityNotFoundException
import android.content.Intent
import android.text.format.DateFormat
import android.text.format.Formatter
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.material3.surfaceColorAtElevation
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.manga.components.ExpandableMangaDescription
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.data.track.novel.asMediaTrack
import eu.kanade.tachiyomi.data.track.novel.asNovelTrack
import eu.kanade.tachiyomi.util.storage.getUriCompat
import eu.kanade.tachiyomi.util.system.copyToClipboard
import eu.kanade.tachiyomi.util.system.isOnline
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.foldersync.NovelContinueElsewhere
import mihon.feature.media.tracking.SyncMeta
import mihon.feature.media.tracking.TrackRow
import mihon.feature.media.tracking.ui.TrackSearchDialog
import mihon.feature.media.tracking.ui.TrackerSlot
import mihon.feature.media.tracking.ui.TrackingSheet
import mihon.feature.novels.NovelChapterGrouping
import mihon.feature.novels.NovelChapterNaming
import mihon.feature.novels.NovelContents
import mihon.feature.novels.NovelDetailLogic
import mihon.feature.novels.NovelDownloadFlow
import mihon.feature.novels.NovelPageState
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.details.DetailsView
import mihon.feature.novels.reader.NovelReaderActivity
import mihon.feature.novels.runtime.NovelBookDetector
import mihon.feature.novels.runtime.NovelBookFile
import mihon.feature.titlepage.TitleAction
import mihon.feature.titlepage.TitleBarActionColor
import mihon.feature.titlepage.TitleMenuEntry
import mihon.feature.titlepage.TitlePageEditorSheet
import mihon.feature.titlepage.TitlePageKind
import mihon.feature.titlepage.TitlePreviewContent
import mihon.feature.titlepage.actionMenuEntry
import mihon.feature.titlepage.libraryMenuEntries
import mihon.feature.titlepage.rememberTitleLayout
import mihon.feature.titlepage.titleBarActions
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Bookmark
import mihon.icons.materialsymbols.rounded.BookmarkAdd
import mihon.icons.materialsymbols.rounded.BookmarkRemove
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Delete
import mihon.icons.materialsymbols.rounded.DoneAll
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.rounded.KeyboardArrowUp
import mihon.icons.materialsymbols.rounded.MoreVert
import mihon.icons.materialsymbols.rounded.Person
import mihon.icons.materialsymbols.rounded.RemoveDone
import mihon.icons.materialsymbols.roundedfilled.CheckCircle
import shiori.domain.media.model.MediaKind
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelKind
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.theme.separator
import tachiyomi.presentation.core.util.tvMenuKey
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.components.YorinTextField
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.LocalDeviceCapabilities
import yorin.navigation.Route
import yorin.navigation.SettingsSection
import java.util.Date
import mihon.icons.materialsymbols.roundedfilled.Bookmark as BookmarkFilled

/** A novel's title page: header, synopsis and the chapters grouped by volume. */
class NovelDetailScreen(private val novelId: Long) : Screen() {

    @OptIn(ExperimentalFoundationApi::class)
    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val context = LocalContext.current
        val caps = LocalDeviceCapabilities.current
        val viewModel = assistedMetroViewModel<NovelDetailViewModel, NovelDetailViewModel.Factory> { create(novelId) }
        val state by viewModel.state.collectAsStateWithLifecycle()
        val snackbar = remember { SnackbarHostState() }
        val page = state.page
        val chapterList = page?.chapterList != false
        val pickFile = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            uri?.let(viewModel::importAgain)
        }
        var oldestFirst by rememberSaveable { mutableStateOf(true) }
        var query by rememberSaveable { mutableStateOf("") }
        var collapsed by rememberSaveable { mutableStateOf(emptySet<String>()) }
        var chapterMenu by remember { mutableStateOf<NovelChapter?>(null) }
        var categorySheet by remember { mutableStateOf(false) }
        var trackingSheet by remember { mutableStateOf(false) }
        var downloadMenu by remember { mutableStateOf(false) }
        val online = remember(state.refreshing, state.error) { context.isOnline() }

        // The check a chapter download stopped at, open in the web view: its host, told to the plugin when it closes.
        var pendingCheckHost by rememberSaveable { mutableStateOf<String?>(null) }
        LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
            pendingCheckHost?.let { host ->
                pendingCheckHost = null
                viewModel.challengePassed(host, context.webViewUserAgent())
            }
        }
        LifecycleResumeEffect(Unit) {
            viewModel.reloadAsync()
            onPauseOrDispose {}
        }
        LaunchedEffect(Unit) {
            viewModel.events.collect { event ->
                when (event) {
                    is NovelDetailViewModel.Event.Message -> snackbar.showSnackbar(event.text)
                    is NovelDetailViewModel.Event.Check -> {
                        val result = snackbar.showSnackbar(
                            event.text,
                            actionLabel = context.stringResource(MR.strings.novels_pass_check),
                            duration = SnackbarDuration.Long,
                        )
                        if (result == SnackbarResult.ActionPerformed) {
                            val host = runCatching { java.net.URI(event.url).host }.getOrNull().orEmpty()
                            pendingCheckHost = host
                            appNavigator.push(Route.WebView(event.url, host))
                        }
                    }
                    is NovelDetailViewModel.Event.NewChapters ->
                        snackbar.showSnackbar(context.stringResource(MR.strings.novels_new_chapters, event.count))
                    is NovelDetailViewModel.Event.TrackUpdated -> snackbar.showSnackbar(
                        context.stringResource(MR.strings.media_track_updated_plain, event.trackers.joinToString(", ")),
                    )
                    is NovelDetailViewModel.Event.TrackFailed -> snackbar.showSnackbar(
                        context.stringResource(
                            if (event.authError) MR.strings.media_track_auth else MR.strings.media_track_failed,
                            event.tracker,
                        ),
                    )
                }
            }
        }

        val novel = state.novel
        val offlineOnly = !online && !state.isLocal
        val rows = remember(state.chapters, query, oldestFirst, offlineOnly) {
            NovelDetailLogic.visible(state.chapters, query, oldestFirst, offlineOnly)
        }
        val groups = remember(rows) { NovelChapterGrouping.groups(rows) { it.volume } }
        val resume = remember(state.chapters) { NovelDetailLogic.resume(state.chapters) }
        val listState = rememberLazyListState()
        val scope = rememberCoroutineScope()
        val merged = rememberMerged(state)
        val isToc = page?.contents == NovelPageState.Contents.TOC
        val contentsRows = remember(isToc, state.toc, state.chapters, state.bookWords, state.wordsPerMinute, query) {
            if (!isToc) {
                emptyList()
            } else {
                val refs = state.chapters.map {
                    NovelContents.ChapterRef(
                        it.id,
                        it.url,
                        it.read,
                        it.progress,
                        it.number.toInt(),
                        state.bookWords[it.url] ?: 0,
                    )
                }
                NovelContents.rows(
                    NovelContents.build(state.toc, refs),
                    NovelDetailLogic.resume(state.chapters)?.id,
                    state.wordsPerMinute,
                    query,
                )
            }
        }
        val open: (NovelChapter) -> Unit = { chapter ->
            context.startActivity(NovelReaderActivity.intent(context, novelId, chapter.id))
        }
        val openSheet: (Int) -> Unit = { tab ->
            resume?.let { context.startActivity(NovelReaderActivity.intent(context, novelId, it.id, tab)) }
        }
        // The lazy list's item index of the current row: the seven items above the rows, volume headers.
        val jumpToCurrent: () -> Unit = {
            var at = 7
            var found: Int? = null
            if (isToc) {
                contentsRows.indexOfFirst { it.current }.takeIf { it >= 0 }?.let { found = at + it }
            } else {
                for (group in groups) {
                    val key = group.volume?.let { NovelChapterNaming.formatNumber(it) } ?: "none"
                    val hasHeader = group.volume != null || groups.size > 1
                    if (hasHeader) at++
                    if (!hasHeader || key !in collapsed) {
                        val i = group.items.indexOfFirst { it.id == resume?.id }
                        if (i >= 0) {
                            found = at + i
                            break
                        }
                        at += group.items.size
                    }
                }
            }
            found?.let { scope.launch { listState.animateScrollToItem(it) } }
        }

        val openWebView: () -> Unit = {
            scope.launch {
                val url = viewModel.novelPageUrl()
                if (url != null) {
                    appNavigator.push(Route.WebView(url, state.novel?.title.orEmpty()))
                } else {
                    snackbar.showSnackbar(context.stringResource(MR.strings.unknown_error))
                }
            }
        }
        val shareBook: () -> Unit = {
            scope.launch {
                val url = viewModel.novelPageUrl()
                if (url != null) {
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, url)
                    }
                    context.startActivity(Intent.createChooser(intent, null))
                } else {
                    snackbar.showSnackbar(context.stringResource(MR.strings.unknown_error))
                }
            }
        }
        val titleLayout = rememberTitleLayout(TitlePageKind.BOOKS).layout
        val webShown = page?.updates == true && !state.fromTracker
        val downloadShown = state.chapters.isNotEmpty() && page?.updates == true && page.chapterList
        val barActions = titleLayout.shownButtons(
            setOfNotNull(
                TitleAction.LIBRARY,
                TitleAction.TRACKING,
                TitleAction.WEB_VIEW.takeIf { webShown },
                TitleAction.SHARE.takeIf { webShown },
                TitleAction.DOWNLOAD.takeIf { downloadShown },
            ),
        )
        var customizing by remember { mutableStateOf(false) }
        val primary = page?.primary
        val finished = state.chapters.isNotEmpty() && state.chapters.all { it.read }
        val readBook = primary == NovelPageState.Primary.BOOK_FILES && !state.refreshing
        val primaryEnabled = when (primary) {
            null -> false
            NovelPageState.Primary.OPEN_EXTERNAL, NovelPageState.Primary.IMPORT_AGAIN -> true
            NovelPageState.Primary.BOOK_FILES -> readBook
            else -> resume != null
        }
        val primaryClick: () -> Unit = {
            when (primary) {
                NovelPageState.Primary.OPEN_EXTERNAL -> state.novel?.let { openInAnotherApp(context, it) }
                NovelPageState.Primary.IMPORT_AGAIN -> try {
                    pickFile.launch(
                        arrayOf("application/epub+zip", "application/pdf", "application/octet-stream"),
                    )
                } catch (_: ActivityNotFoundException) {
                    Toast.makeText(
                        context,
                        context.stringResource(
                            if (!caps.hasFilePicker) MR.strings.tv_no_file_picker else MR.strings.file_picker_error,
                        ),
                        Toast.LENGTH_LONG,
                    ).show()
                }
                NovelPageState.Primary.BOOK_FILES -> viewModel.openBookFiles(readWhenDone = true)
                else -> resume?.let(open)
            }
        }
        val primaryText = if (primary != null && page != null) {
            primaryLabel(
                primary,
                resume,
                NovelDetailLogic.hasStarted(state.chapters),
                finished,
                page.isBook,
                contentsRows,
            )
        } else {
            ""
        }

        Scaffold(
            topBar = {
                // Transparent over the cover backdrop, a bar once the list has moved (as the manga title page).
                val atTop by remember {
                    derivedStateOf {
                        listState.firstVisibleItemIndex == 0 && listState.firstVisibleItemScrollOffset == 0
                    }
                }
                val barAlpha by animateFloatAsState(if (atTop) 0f else 1f, label = "Top Bar Background")
                AppBar(
                    title = null,
                    backgroundColor = MaterialTheme.colorScheme.surfaceColorAtElevation(3.dp).copy(alpha = barAlpha),
                    navigateUp = { if (navigator.canPop) navigator.pop() else appNavigator.pop() },
                    actions = {
                        if (downloadShown) {
                            Box {
                                DropdownMenu(expanded = downloadMenu, onDismissRequest = { downloadMenu = false }) {
                                    DownloadMenu(state, resume, viewModel) { downloadMenu = false }
                                }
                            }
                        }
                        val entries = buildList {
                            if (webShown) {
                                add(
                                    TitleMenuEntry(
                                        id = "webView",
                                        title = stringResource(MR.strings.action_open_in_web_view),
                                        onClick = openWebView,
                                    ),
                                )
                            }
                            add(
                                TitleMenuEntry(
                                    id = "searchElsewhere",
                                    title = stringResource(MR.strings.novels_search_elsewhere),
                                    onClick = { navigator.push(NovelQueryScreen(novel?.title.orEmpty())) },
                                ),
                            )
                            add(
                                TitleMenuEntry(
                                    id = "details",
                                    title = stringResource(
                                        if (state.details == DetailsView.Unlinked) {
                                            MR.strings.novels_details_find_menu
                                        } else {
                                            MR.strings.novels_details_change_match
                                        },
                                    ),
                                    onClick = viewModel::openMatchSheet,
                                ),
                            )
                            if (state.details is DetailsView.Linked) {
                                add(
                                    TitleMenuEntry(
                                        id = "unlink",
                                        title = stringResource(MR.strings.novels_details_unlink),
                                        onClick = viewModel::unlinkDetails,
                                    ),
                                )
                            }
                            add(
                                TitleMenuEntry(
                                    id = "editCategories",
                                    title = stringResource(MR.strings.action_edit_categories),
                                    onClick = { categorySheet = true },
                                ),
                            )
                            if (webShown) {
                                add(
                                    TitleMenuEntry(
                                        id = "refresh",
                                        title = stringResource(MR.strings.action_webview_refresh),
                                        onClick = viewModel::refresh,
                                    ),
                                )
                            }
                            if (state.chapters.isNotEmpty()) {
                                add(
                                    TitleMenuEntry(
                                        id = "markRead",
                                        title = stringResource(MR.strings.novels_mark_all_read),
                                        onClick = { viewModel.setRead(state.chapters.map { it.id }, true) },
                                    ),
                                )
                            }
                            if (page?.bookFilesAction == true) {
                                add(
                                    TitleMenuEntry(
                                        id = "bookFiles",
                                        title = stringResource(MR.strings.novels_download_book),
                                        onClick = { viewModel.openBookFiles() },
                                    ),
                                )
                            }
                            NovelKind.entries.filter { it != novel?.kind }.forEach { kind ->
                                add(
                                    TitleMenuEntry(
                                        id = "markAs",
                                        title = stringResource(MR.strings.novels_mark_as, kind.label()),
                                        onClick = { viewModel.setKind(kind) },
                                    ),
                                )
                            }
                            if (webShown) {
                                add(
                                    TitleMenuEntry(
                                        id = "share",
                                        title = stringResource(MR.strings.action_share),
                                        onClick = shareBook,
                                    ),
                                )
                            }
                            if (downloadShown) {
                                add(
                                    TitleMenuEntry(
                                        id = "download",
                                        title = stringResource(MR.strings.action_download),
                                        onClick = { downloadMenu = true },
                                    ),
                                )
                            }
                        }
                        TitleBarActionColor(titleLayout) {
                            AppBarActions(
                                titleBarActions(
                                    layout = titleLayout,
                                    inBar = barActions,
                                    entries = entries,
                                    onShare = shareBook.takeIf { webShown },
                                    onCustomize = { customizing = true },
                                    actionEntries = mapOf(
                                        TitleAction.LIBRARY to libraryMenuEntries(
                                            inLibrary = novel?.favorite == true,
                                            onToggle = { novel?.let { viewModel.setFavorite(!it.favorite) } },
                                            onEditCategories = { categorySheet = true },
                                        ),
                                        TitleAction.TRACKING to listOf(
                                            actionMenuEntry(TitleAction.TRACKING) { trackingSheet = true },
                                        ),
                                    ),
                                ),
                            )
                        }
                    },
                )
            },
            snackbarHost = { SnackbarHost(snackbar) },
        ) { padding ->
            when {
                state.loading -> NovelDetailSkeleton(Modifier.padding(padding))
                novel == null -> EmptyScreen(
                    message = stringResource(MR.strings.novels_missing),
                    modifier = Modifier.padding(padding),
                )
                else -> LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(
                        bottom = padding.calculateBottomPadding() + 24.dp,
                    ),
                ) {
                    item(key = "header") {
                        NovelInfoBox(
                            state = state,
                            contentsRows = contentsRows,
                            appBarPadding = padding.calculateTopPadding(),
                            onSearch = { navigator.push(NovelQueryScreen(it)) },
                        )
                    }
                    // iOS's primary button under the header (Read / Continue / Download & read), then the progress line.
                    item(key = "primary") {
                        val sheet = state.bookFileSheet
                        val downloading = primary == NovelPageState.Primary.BOOK_FILES && sheet?.active != null
                        val percent = sheet?.let { NovelDetailLogic.downloadPercent(it.bytes, it.total) }
                        NovelPrimaryButton(
                            text = when {
                                !downloading -> primaryText
                                percent != null -> stringResource(MR.strings.novels_book_downloading_percent, percent)
                                else -> stringResource(MR.strings.novels_book_downloading)
                            },
                            enabled = primaryEnabled,
                            downloading = downloading,
                            percent = percent,
                            onClick = primaryClick,
                        )
                    }
                    item(key = "progress") { NovelProgressLine(state, resume) }
                    item(key = "actions") {
                        NovelActionRow(
                            layout = titleLayout,
                            favorite = novel.favorite,
                            trackingCount = state.tracks.size,
                            onAddToLibrary = { viewModel.setFavorite(!novel.favorite) },
                            onEditCategory = { categorySheet = true },
                            onTracking = { trackingSheet = true },
                            onWebView = openWebView.takeIf { webShown },
                            onShare = shareBook.takeIf { webShown },
                            onDownload = { downloadMenu = true }.takeIf { downloadShown },
                        )
                    }
                    item(key = "continueElsewhere") {
                        NovelContinueElsewhere(
                            novelId = novelId,
                            refreshKey = state.chapters,
                            onOpen = { id -> state.chapters.firstOrNull { it.id == id }?.let(open) },
                        )
                    }
                    item(key = "about") {
                        ExpandableMangaDescription(
                            defaultExpandState = false,
                            description = merged?.description,
                            tagsProvider = { merged?.genres },
                            notes = "",
                            onTagSearch = { navigator.push(NovelQueryScreen(it)) },
                            onCopyTagToClipboard = { context.copyToClipboard(it, it) },
                            onEditNotes = {},
                        )
                    }
                    if (chapterList) {
                        item(key = "chaptersHeader") {
                            if (isToc) {
                                ContentsHeader(
                                    onJump = jumpToCurrent.takeIf { resume != null },
                                    count = state.chapters.size,
                                    minutes = state.bookWords.values.sum().takeIf { it > 0 }?.let {
                                        NovelReadingMath.minutes(it.toDouble(), state.wordsPerMinute).toInt()
                                            .coerceAtLeast(1)
                                    },
                                )
                            } else {
                                ChaptersHeader(
                                    count = state.chapters.size,
                                    onJump = jumpToCurrent.takeIf { resume != null },
                                    offline = offlineOnly,
                                    oldestFirst = oldestFirst,
                                    onToggleOrder = { oldestFirst = !oldestFirst },
                                )
                            }
                        }
                        if (state.chapters.isNotEmpty()) {
                            item(key = "search") {
                                IosSearchField(
                                    query = query,
                                    onQueryChange = { query = it },
                                    placeholder = stringResource(MR.strings.novels_search_chapters),
                                )
                            }
                        }
                        when {
                            state.chapters.isEmpty() && state.refreshing -> item(key = "loadingChapters") {
                                ChapterSkeletons()
                            }
                            state.chapters.isEmpty() && state.error != null -> item(key = "error") {
                                NovelErrorState(
                                    error = state.error!!,
                                    site = state.site,
                                    onRetry = viewModel::refresh,
                                    // A list item has no height bound, and EmptyScreen scrolls: it needs one.
                                    modifier = Modifier.height(320.dp),
                                    onPassed = { host, agent -> viewModel.challengePassed(host, agent) },
                                )
                            }
                            isToc -> if (contentsRows.isEmpty()) {
                                item(key = "noContents") {
                                    Text(
                                        text = stringResource(MR.strings.novels_contents_none),
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 24.dp),
                                    )
                                }
                            } else {
                                itemsIndexed(contentsRows, key = { i, _ -> "t$i" }) { i, row ->
                                    Column(Modifier.groupedRow(i, contentsRows.size)) {
                                        if (i > 0) RowDivider()
                                        NovelContentRow(
                                            row = row,
                                            onClick = row.chapterId?.let { id ->
                                                { state.chapters.firstOrNull { it.id == id }?.let(open) }
                                            },
                                        )
                                    }
                                }
                            }
                            rows.isEmpty() -> item(key = "none") {
                                Text(
                                    text = stringResource(
                                        if (offlineOnly) {
                                            MR.strings.novels_offline_empty
                                        } else {
                                            MR.strings.novels_no_chapters
                                        },
                                    ),
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 24.dp),
                                )
                            }
                            else -> groups.forEach { group ->
                                val key = group.volume?.let { NovelChapterNaming.formatNumber(it) } ?: "none"
                                val hasHeader = group.volume != null || groups.size > 1
                                if (hasHeader) {
                                    item(key = "v$key") {
                                        VolumeHeader(
                                            volume = group.volume,
                                            count = group.items.size,
                                            expanded = key !in collapsed,
                                            onToggle = {
                                                collapsed = if (key in collapsed) collapsed - key else collapsed + key
                                            },
                                        )
                                    }
                                }
                                if (!hasHeader || key !in collapsed) {
                                    itemsIndexed(group.items, key = { _, it -> "c" + it.id }) { index, chapter ->
                                        Column(Modifier.groupedRow(index, group.items.size)) {
                                            if (index > 0) RowDivider()
                                            ChapterRow(
                                                chapter = chapter,
                                                current = chapter.id == resume?.id,
                                                downloading = chapter.id in state.downloading,
                                                onClick = { open(chapter) },
                                                onLongClick = { chapterMenu = chapter },
                                                onToggleRead = { viewModel.setRead(listOf(chapter.id), !chapter.read) },
                                                onToggleBookmark = {
                                                    viewModel.setBookmark(listOf(chapter.id), !chapter.bookmark)
                                                },
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                    item(key = "detailsCard") {
                        if (merged != null) {
                            NovelSideCard(stringResource(MR.strings.novels_details_card)) {
                                NovelDetailsBlock(
                                    view = state.details,
                                    merged = merged,
                                    onFind = viewModel::openMatchSheet,
                                    onRetry = { viewModel.loadDetails(force = true) },
                                    modifier = Modifier.padding(top = 0.dp),
                                )
                            }
                        }
                    }
                    item(key = "yourReading") {
                        NovelYourReading(
                            state = state,
                            onOpenBookmarks = { openSheet(1) },
                            onOpenHighlights = { openSheet(2) },
                        )
                    }
                    item(key = "sourceCard") {
                        NovelSideCard(stringResource(MR.strings.novels_source_card)) {
                            Text(sourceLine(state), style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            }
        }

        chapterMenu?.let { chapter ->
            ChapterSheet(
                chapter = chapter,
                canDownload = !state.isLocal,
                onDismiss = { chapterMenu = null },
                onRead = { viewModel.setRead(listOf(chapter.id), !chapter.read) },
                onBookmark = { viewModel.setBookmark(listOf(chapter.id), !chapter.bookmark) },
                onPrevious = { viewModel.markPreviousRead(chapter) },
                onDownload = {
                    if (chapter.downloaded) {
                        viewModel.removeDownloads(listOf(chapter))
                    } else {
                        viewModel.download(listOf(chapter))
                    }
                },
            )
        }
        if (trackingSheet) {
            val slots = state.trackers.map { api ->
                val track = state.tracks.firstOrNull { it.trackerId == api.trackerId }
                TrackerSlot(
                    api.trackerId,
                    api.name,
                    track?.let { TrackRow(it.asMediaTrack(), null, SyncMeta(), MediaKind.OTHER) },
                )
            }
            val openUrl = LocalUriHandler.current
            TrackingSheet(
                slots = slots,
                trackerNames = listOf("AniList", "MyAnimeList", "Hardcover", "Novel Updates", "NovelList"),
                onStatus = { row, status -> viewModel.setTrackStatus(row.track.asNovelTrack(), status) },
                onProgress = { row, chapter -> viewModel.setTrackProgress(row.track.asNovelTrack(), chapter) },
                onScore = viewModel::setTrackScore,
                onRetry = { row -> viewModel.retryTrack(row.track.asNovelTrack()) },
                onLogIn = {
                    trackingSheet = false
                    appNavigator.push(Route.Settings(SettingsSection.TRACKING))
                },
                onOpen = { row -> row.track.remoteUrl.takeIf { it.isNotBlank() }?.let(openUrl::openUri) },
                onRemove = { row, remote -> viewModel.removeTrack(row.track.asNovelTrack(), remote) },
                onAdd = viewModel::trackWith,
                onDismissRequest = { trackingSheet = false },
                reading = true,
            )
        }
        state.searchFor?.let { api ->
            TrackSearchDialog(
                trackerName = api.name,
                initialQuery = novel?.title.orEmpty(),
                search = viewModel::searchTracker,
                onPick = viewModel::pickSearchResult,
                onDismissRequest = viewModel::closeSearch,
                countUnit = "ch",
            )
        }
        state.bookFileSheet?.let { sheet ->
            BookFileSheet(
                sheet = sheet,
                onPick = viewModel::downloadBookFile,
                onCancel = viewModel::cancelBookFile,
                onDismiss = viewModel::closeBookFiles,
                onCheckOpened = viewModel::checkWindowOpened,
                onCheckClosed = viewModel::checkWindowClosed,
                onRetry = viewModel::downloadBookFile,
                onOpen = { id ->
                    viewModel.closeBookFiles()
                    appNavigator.push(Route.NovelDetail(id))
                },
                onReplaced = { id ->
                    // The book took this page's place (`docs/NOVELS_PLAN.md`, "Import"): Back goes where this came from.
                    viewModel.closeBookFiles()
                    appNavigator.replace(Route.NovelDetail(id))
                },
            )
        }
        state.matchSheet?.let { sheet ->
            NovelFindDetailsSheet(
                sheet = sheet,
                currentId = (state.details as? DetailsView.Linked)?.details?.id,
                onSearch = viewModel::searchMatch,
                onChoose = viewModel::chooseMatch,
                onDismiss = viewModel::closeMatchSheet,
            )
        }
        if (categorySheet) {
            CategorySheet(
                state = state,
                onDismiss = { categorySheet = false },
                onToggle = viewModel::toggleCategory,
                onCreate = viewModel::createCategory,
            )
        }
        if (customizing && novel != null) {
            val author = novel.author?.takeIf { it.isNotBlank() }
            TitlePageEditorSheet(
                kind = TitlePageKind.BOOKS,
                content = TitlePreviewContent(
                    title = novel.title,
                    details = listOfNotNull(author?.let { MaterialSymbols.Rounded.Person to it }),
                    inLibrary = novel.favorite,
                    cover = remember(novel) { context.appGraph.novelFiles.cover(novel) },
                ),
                onDismiss = { customizing = false },
            )
        }
    }
}

/** The stored book in the system's default app, or a chooser (a content URI, read access granted to the app). */
private fun openInAnotherApp(context: android.content.Context, novel: shiori.domain.novel.model.Novel) {
    val graph = context.appGraph
    val file = graph.novelFiles.bookFile(novel) ?: return
    val mime = NovelBookDetector.mimeType(graph.novelFiles.format(novel))
    val intent = Intent(Intent.ACTION_VIEW)
        .setDataAndType(file.getUriCompat(context), mime)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    try {
        context.startActivity(Intent.createChooser(intent, null).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    } catch (_: ActivityNotFoundException) {
        Toast.makeText(context, context.stringResource(MR.strings.novels_no_app_for_file), Toast.LENGTH_SHORT).show()
    }
}

@Composable
private fun DownloadMenu(
    state: NovelDetailViewModel.State,
    from: NovelChapter?,
    viewModel: NovelDetailViewModel,
    close: () -> Unit,
) {
    if (state.isLocal) {
        YorinDropdownMenuItem(
            label = stringResource(MR.strings.novels_book_is_local),
            enabled = false,
            onClick = close,
        )
        return
    }
    listOf(1, 5, 10).forEach { count ->
        YorinDropdownMenuItem(
            label = pluralStringResource(MR.plurals.novels_download_next, count, count),
            onClick = {
                close()
                viewModel.download(NovelDetailLogic.nextToDownload(state.chapters, from, count))
            },
        )
    }
    YorinDropdownMenuItem(
        label = stringResource(MR.strings.novels_download_all),
        onClick = {
            close()
            viewModel.download(state.chapters.filter { !it.downloaded })
        },
    )
    DropdownMenuItem(
        text = { Text(stringResource(MR.strings.novels_delete_downloads)) },
        isDestructive = true,
        enabled = state.chapters.any { it.downloaded },
        onClick = {
            close()
            viewModel.removeDownloads(state.chapters)
        },
    )
}

@Composable
private fun sourceLine(state: NovelDetailViewModel.State): String {
    val novel = state.novel ?: return ""
    val external = state.externalFormat
    return if (external != null) {
        stringResource(MR.strings.novels_source_file, external.uppercase())
    } else if (state.isLocal) {
        stringResource(
            if (state.page?.primary == NovelPageState.Primary.OPEN_PDF) {
                MR.strings.novels_source_pdf
            } else {
                MR.strings.novels_source_epub
            },
        )
    } else if (state.fromTracker) {
        stringResource(MR.strings.novels_source_tracker)
    } else {
        stringResource(MR.strings.novels_source_plugin, state.site.ifBlank { stringResource(MR.strings.novels_title) })
    }
}

@Composable
private fun RowDivider() {
    HorizontalDivider(
        modifier = Modifier.padding(start = 16.dp),
        thickness = 0.5.dp,
        color = MaterialTheme.colorScheme.separator,
    )
}

/** The manga chapter header's insets and title style, with the jump and sort buttons beside it. */
@Composable
private fun SectionHeader(
    title: String,
    summary: String?,
    onJump: (() -> Unit)?,
    modifier: Modifier = Modifier,
    trailing: @Composable () -> Unit = {},
) {
    Row(
        modifier = modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 16.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(MaterialTheme.padding.extraSmall)) {
            Text(
                text = title,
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
        }
        onJump?.let {
            TextButton(onClick = it) {
                Text(stringResource(MR.strings.novels_rd_jump_current), color = novelAccentText())
            }
        }
        trailing()
    }
}

@Composable
private fun ContentsHeader(count: Int, minutes: Int?, onJump: (() -> Unit)?) {
    SectionHeader(
        title = stringResource(MR.strings.novels_contents),
        summary = listOfNotNull(
            pluralStringResource(MR.plurals.novels_sections_count, count, count),
            minutes?.let { totalText(it) },
        ).joinToString(" · "),
        onJump = onJump,
    )
}

@Composable
private fun ChaptersHeader(
    count: Int,
    onJump: (() -> Unit)?,
    offline: Boolean,
    oldestFirst: Boolean,
    onToggleOrder: () -> Unit,
) {
    SectionHeader(
        title = pluralStringResource(MR.plurals.manga_num_chapters, count, count),
        summary = if (offline) stringResource(MR.strings.novels_offline_heading) else null,
        onJump = onJump,
    ) {
        TextButton(onClick = onToggleOrder) {
            Text(stringResource(if (oldestFirst) MR.strings.novels_oldest_first else MR.strings.novels_newest_first))
            Icon(
                if (oldestFirst) MaterialSymbols.Rounded.KeyboardArrowDown else MaterialSymbols.Rounded.KeyboardArrowUp,
                null,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun VolumeHeader(volume: Double?, count: Int, expanded: Boolean, onToggle: () -> Unit) {
    val title = volume?.let { stringResource(MR.strings.novels_volume, NovelChapterNaming.formatNumber(it)) }
        ?: stringResource(MR.strings.novels_chapters)
    val description = stringResource(
        if (expanded) MR.strings.novels_collapse else MR.strings.novels_expand,
        title,
    )
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .clickable(onClick = onToggle)
            .semantics { contentDescription = description }
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            if (expanded) MaterialSymbols.Rounded.KeyboardArrowDown else MaterialSymbols.Rounded.KeyboardArrowUp,
            null,
            modifier = Modifier.size(20.dp),
        )
        Text(
            text = "$title · " + pluralStringResource(MR.plurals.novels_chapters_count, count, count),
            style = MaterialTheme.typography.titleSmall,
            modifier = Modifier.padding(start = 8.dp),
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChapterRow(
    chapter: NovelChapter,
    current: Boolean,
    downloading: Boolean,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    onToggleRead: () -> Unit,
    onToggleBookmark: () -> Unit,
) {
    val context = LocalContext.current
    val caps = LocalDeviceCapabilities.current
    val swipe = rememberSwipeToDismissBoxState(
        confirmValueChange = { value ->
            when (value) {
                SwipeToDismissBoxValue.StartToEnd -> onToggleRead()
                SwipeToDismissBoxValue.EndToStart -> onToggleBookmark()
                SwipeToDismissBoxValue.Settled -> Unit
            }
            false
        },
    )
    val date = chapter.dateUpload.takeIf { it > 0 }?.let { DateFormat.getMediumDateFormat(context).format(Date(it)) }
    val dim = if (chapter.read) 0.5f else 1f
    SwipeToDismissBox(
        state = swipe,
        backgroundContent = {
            val toRead = swipe.dismissDirection == SwipeToDismissBoxValue.StartToEnd
            Box(
                Modifier
                    .fillMaxSize()
                    .background(if (toRead) IosColors.Green else IosColors.Orange)
                    .padding(horizontal = 20.dp),
                contentAlignment = if (toRead) Alignment.CenterStart else Alignment.CenterEnd,
            ) {
                Icon(
                    if (toRead) {
                        if (chapter.read) MaterialSymbols.Rounded.RemoveDone else MaterialSymbols.Rounded.DoneAll
                    } else {
                        if (chapter.bookmark) {
                            MaterialSymbols.Rounded.BookmarkRemove
                        } else {
                            MaterialSymbols.Rounded.BookmarkAdd
                        }
                    },
                    contentDescription = null,
                    tint = Color.White,
                )
            }
        },
    ) {
        Row(
            modifier = Modifier.background(MaterialTheme.colorScheme.card),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                Modifier
                    .width(3.dp)
                    .height(28.dp)
                    .background(if (current) novelAccentText() else Color.Transparent, RoundedCornerShape(2.dp)),
            )
            Box(Modifier.padding(start = 10.dp).size(20.dp), contentAlignment = Alignment.Center) {
                when {
                    chapter.read -> Icon(
                        MaterialSymbols.RoundedFilled.CheckCircle,
                        stringResource(MR.strings.novels_read),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(18.dp),
                    )
                    chapter.progress > 0 -> Box(Modifier.size(9.dp).background(novelAccentText(), CircleShape))
                }
            }
            GroupedRow(
                title = chapter.name,
                subtitle = date,
                chevron = false,
                titleColor = MaterialTheme.colorScheme.onSurface.copy(alpha = dim),
                modifier = Modifier
                    .weight(1f)
                    .tvMenuKey(onLongClick)
                    .combinedClickable(onClick = onClick, onLongClick = onLongClick),
                trailing = {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        if (chapter.bookmark) {
                            Icon(
                                MaterialSymbols.RoundedFilled.BookmarkFilled,
                                stringResource(MR.strings.action_filter_bookmarked),
                                tint = IosColors.Orange,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                        if (downloading) {
                            androidx.compose.material3.CircularProgressIndicator(
                                Modifier.size(16.dp),
                                strokeWidth = 2.dp,
                            )
                        } else if (chapter.downloaded) {
                            Icon(
                                MaterialSymbols.Rounded.Download,
                                stringResource(MR.strings.novels_downloaded),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                        if (!chapter.read && NovelReadingMath.percent(chapter.progress) > 0) {
                            Text(
                                text = "${NovelReadingMath.percent(chapter.progress)}%",
                                style = MaterialTheme.typography.labelMedium,
                                color = novelAccentText(),
                            )
                        }
                    }
                },
            )
            // The remote cannot swipe, and holding OK is hidden: read, bookmark and download sit in this sheet.
            if (!caps.supportsTouchGestures) {
                IconButton(onClick = onLongClick) {
                    Icon(MaterialSymbols.Rounded.MoreVert, stringResource(MR.strings.label_more))
                }
            }
        }
    }
}

@Composable
private fun ChapterSheet(
    chapter: NovelChapter,
    canDownload: Boolean,
    onDismiss: () -> Unit,
    onRead: () -> Unit,
    onBookmark: () -> Unit,
    onPrevious: () -> Unit,
    onDownload: () -> Unit,
) {
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(vertical = 20.dp)) {
            Text(
                text = chapter.name,
                style = MaterialTheme.typography.titleMedium,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            GroupedSection {
                val act: (() -> Unit) -> () -> Unit = { action ->
                    {
                        action()
                        onDismiss()
                    }
                }
                GroupedRow(
                    title = stringResource(
                        if (chapter.read) MR.strings.novels_mark_unread else MR.strings.novels_mark_read,
                    ),
                    icon = if (chapter.read) MaterialSymbols.Rounded.RemoveDone else MaterialSymbols.Rounded.DoneAll,
                    iconColor = IosColors.Green,
                    chevron = false,
                    onClick = act(onRead),
                )
                GroupedDivider()
                GroupedRow(
                    title = stringResource(
                        if (chapter.bookmark) MR.strings.novels_remove_bookmark else MR.strings.novels_bookmark,
                    ),
                    icon = MaterialSymbols.Rounded.Bookmark,
                    iconColor = IosColors.Orange,
                    chevron = false,
                    onClick = act(onBookmark),
                )
                GroupedDivider()
                GroupedRow(
                    title = stringResource(MR.strings.novels_mark_previous_read),
                    icon = MaterialSymbols.Rounded.Check,
                    iconColor = IosColors.Blue,
                    chevron = false,
                    onClick = act(onPrevious),
                )
                if (canDownload) {
                    GroupedDivider()
                    GroupedRow(
                        title = stringResource(
                            if (chapter.downloaded) MR.strings.novels_delete_download else MR.strings.action_download,
                        ),
                        icon = if (chapter.downloaded) {
                            MaterialSymbols.Rounded.Delete
                        } else {
                            MaterialSymbols.Rounded.Download
                        },
                        iconColor = IosColors.Indigo,
                        chevron = false,
                        onClick = act(onDownload),
                    )
                }
            }
        }
    }
}

/** "Download book": the files the plugin offers, then the running download and its result. */
@Composable
private fun BookFileSheet(
    sheet: NovelDetailViewModel.BookFileSheet,
    onPick: (NovelBookFile) -> Unit,
    onCancel: () -> Unit,
    onDismiss: () -> Unit,
    onCheckOpened: () -> Unit,
    onCheckClosed: (host: String, userAgent: String?) -> Unit,
    onRetry: (NovelBookFile) -> Unit,
    onOpen: (Long) -> Unit,
    onReplaced: (Long) -> Unit,
) {
    val context = LocalContext.current
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    var pendingHost by rememberSaveable { mutableStateOf<String?>(null) }
    // An event effect, not a resume effect: setting the host must not fire it before the WebView opens.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        pendingHost?.let { host ->
            pendingHost = null
            onCheckClosed(host, context.webViewUserAgent())
        }
    }
    // The download asked for a check: the window opens at the address that showed it, and the download waits for it.
    LaunchedEffect(sheet.confirmUrl) {
        sheet.confirmUrl?.let { url ->
            val host = runCatching { java.net.URI(url).host }.getOrNull().orEmpty()
            pendingHost = host
            onCheckOpened()
            appNavigator.push(Route.WebView(url, host))
        }
    }
    LaunchedEffect(sheet.replacedBy) {
        sheet.replacedBy?.let(onReplaced)
    }
    // "Download & read": the finished book opens by itself (unless it already replaced this page).
    LaunchedEffect(sheet.importedId) {
        if (sheet.readWhenDone && sheet.importedId != null && sheet.replacedBy == null) onOpen(sheet.importedId)
    }
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(vertical = 20.dp)) {
            Text(
                text = stringResource(MR.strings.novels_download_book),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            val active = sheet.active
            when {
                sheet.importedId != null -> {
                    Text(
                        text = stringResource(MR.strings.novels_book_done),
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                    )
                    TextButton(
                        onClick = { onOpen(sheet.importedId) },
                        modifier = Modifier.padding(horizontal = 12.dp).heightIn(min = 48.dp),
                    ) {
                        Text(stringResource(MR.strings.novels_book_open), color = novelAccentText())
                    }
                }
                active != null -> {
                    Column(
                        Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(bookFileTitle(active), style = MaterialTheme.typography.bodyLarge, maxLines = 2)
                        val phase = bookFilePhaseText(sheet)
                        val total = sheet.total?.takeIf { it > 0 }
                        if (total != null) {
                            LinearProgressIndicator(
                                progress = { (sheet.bytes.toFloat() / total).coerceIn(0f, 1f) },
                                modifier = Modifier.fillMaxWidth(),
                                color = novelAccentText(),
                            )
                        } else {
                            LinearProgressIndicator(Modifier.fillMaxWidth(), color = novelAccentText())
                        }
                        Text(
                            text = phase ?: if (total != null) {
                                stringResource(
                                    MR.strings.novels_book_progress,
                                    Formatter.formatShortFileSize(context, sheet.bytes),
                                    Formatter.formatShortFileSize(context, total),
                                )
                            } else {
                                Formatter.formatShortFileSize(context, sheet.bytes)
                            },
                            style = MaterialTheme.typography.bodySmall,
                        )
                        TextButton(onClick = onCancel, modifier = Modifier.heightIn(min = 48.dp)) {
                            Text(stringResource(MR.strings.action_cancel))
                        }
                    }
                }
                else -> {
                    sheet.error?.let { error ->
                        Text(
                            text = when (error) {
                                is NovelDetailViewModel.BookFileError.WebPage ->
                                    stringResource(MR.strings.novels_book_web_page, error.host, error.status)
                                NovelDetailViewModel.BookFileError.Archive ->
                                    stringResource(MR.strings.novels_book_archive)
                                NovelDetailViewModel.BookFileError.Unknown ->
                                    stringResource(MR.strings.novels_book_unknown)
                                NovelDetailViewModel.BookFileError.TooLarge ->
                                    stringResource(MR.strings.novels_book_too_large)
                                is NovelDetailViewModel.BookFileError.Challenge ->
                                    stringResource(MR.strings.novels_book_challenge)
                                is NovelDetailViewModel.BookFileError.Message ->
                                    stringResource(MR.strings.novels_book_failed, error.text)
                            },
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                        )
                    }
                    sheet.retry?.let { file ->
                        TextButton(
                            onClick = { onRetry(file) },
                            modifier = Modifier.padding(horizontal = 12.dp).heightIn(min = 48.dp),
                        ) {
                            Text(stringResource(MR.strings.action_retry), color = novelAccentText())
                        }
                    }
                    (sheet.error as? NovelDetailViewModel.BookFileError.Challenge)?.url?.let { url ->
                        TextButton(
                            onClick = {
                                val host = runCatching { java.net.URI(url).host }.getOrNull().orEmpty()
                                pendingHost = host
                                appNavigator.push(Route.WebView(url, host))
                            },
                            modifier = Modifier.padding(horizontal = 12.dp).heightIn(min = 48.dp),
                        ) {
                            Text(stringResource(MR.strings.novels_open_check), color = novelAccentText())
                        }
                    }
                    when {
                        sheet.loading -> {
                            LinearProgressIndicator(
                                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
                                color = novelAccentText(),
                            )
                            TextButton(
                                onClick = onDismiss,
                                modifier = Modifier.padding(horizontal = 12.dp).heightIn(min = 48.dp),
                            ) {
                                Text(stringResource(MR.strings.action_cancel))
                            }
                        }
                        sheet.files.isEmpty() && sheet.error == null -> Text(
                            text = stringResource(MR.strings.novels_book_files_empty),
                            style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                        )
                        sheet.files.isNotEmpty() -> GroupedSection {
                            sheet.files.forEachIndexed { index, file ->
                                if (index > 0) GroupedDivider()
                                GroupedRow(
                                    title = bookFileTitle(file),
                                    subtitle = listOfNotNull(
                                        bookFileHint(file),
                                        file.size?.let { Formatter.formatShortFileSize(context, it) },
                                    ).joinToString(" · "),
                                    chevron = false,
                                    onClick = { onPick(file) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * The row's second line while the download waits for something other than bytes: what the plugin reports ("Waiting for
 * the download link — 12s") or the flow's step (a check, a restart); null while the file itself comes in.
 */
@Composable
private fun bookFilePhaseText(sheet: NovelDetailViewModel.BookFileSheet): String? {
    sheet.progress?.let { progress ->
        val base = progress.message?.trim()?.takeIf { it.isNotEmpty() } ?: stringResource(
            when (progress.phase) {
                "checking" -> MR.strings.novels_phase_checking
                "waiting" -> MR.strings.novels_phase_waiting
                "resolving" -> MR.strings.novels_phase_resolving
                "downloading" -> MR.strings.novels_phase_downloading
                else -> MR.strings.novels_phase_preparing
            },
        )
        val left = NovelDownloadFlow.secondsLeft(progress.remainingSeconds)
        return if (left != null) stringResource(MR.strings.novels_phase_seconds, base, left) else base
    }
    return when (sheet.step) {
        NovelDownloadFlow.Step.Checking -> stringResource(MR.strings.novels_step_checking)
        NovelDownloadFlow.Step.Confirming -> stringResource(MR.strings.novels_step_confirming)
        NovelDownloadFlow.Step.Restarting -> stringResource(MR.strings.novels_step_restarting)
        NovelDownloadFlow.Step.Running -> null
    }
}

/** The plugin's hint, else the url's extension, else "File". */
@Composable
private fun bookFileHint(file: NovelBookFile): String {
    val extension = file.url.substringBefore('?').substringBefore('#').substringAfterLast('/')
        .substringAfterLast('.', "").takeIf { it.length in 2..4 && it.all(Char::isLetterOrDigit) }
    return (file.format ?: extension)?.uppercase() ?: stringResource(MR.strings.novels_book_file)
}

/** The file's name, else the last part of its url. */
private fun bookFileTitle(file: NovelBookFile): String =
    file.name ?: file.url.substringBefore('?').substringBefore('#').trimEnd('/').substringAfterLast('/')

@Composable
private fun CategorySheet(
    state: NovelDetailViewModel.State,
    onDismiss: () -> Unit,
    onToggle: (shiori.domain.novel.model.NovelCategory) -> Unit,
    onCreate: (String) -> Unit,
) {
    var name by remember { mutableStateOf("") }
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(vertical = 20.dp)) {
            Text(
                text = stringResource(MR.strings.action_edit_categories),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            if (state.categories.isNotEmpty()) {
                GroupedSection {
                    state.categories.forEachIndexed { index, category ->
                        if (index > 0) GroupedDivider()
                        GroupedRow(
                            title = category.name,
                            chevron = false,
                            trailing = {
                                if (category.id in state.categoryIds) {
                                    Icon(MaterialSymbols.Rounded.Check, null, tint = novelAccentText())
                                }
                            },
                            onClick = { onToggle(category) },
                        )
                    }
                }
            }
            Row(
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                YorinTextField(
                    value = name,
                    onValueChange = { name = it },
                    label = stringResource(MR.strings.novels_new_category),
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                TextButton(
                    onClick = {
                        onCreate(name)
                        name = ""
                    },
                    enabled = name.isNotBlank(),
                    modifier = Modifier.heightIn(min = 48.dp),
                ) {
                    Text(stringResource(MR.strings.action_add))
                }
            }
        }
    }
}

@Composable
private fun NovelDetailSkeleton(modifier: Modifier = Modifier) {
    Column(modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            NovelSkeletonCell(Modifier.width(120.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                repeat(3) { SkeletonLine(if (it == 0) 0.4f else 0.9f) }
            }
        }
        ChapterSkeletons()
    }
}

@Composable
private fun ChapterSkeletons() {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        repeat(6) { SkeletonLine(if (it % 2 == 0) 0.8f else 0.6f) }
    }
}

@Composable
private fun SkeletonLine(fraction: Float) {
    Spacer(
        Modifier
            .fillMaxWidth(fraction)
            .heightIn(min = 14.dp)
            .clip(RoundedCornerShape(4.dp))
            .background(MaterialTheme.colorScheme.surfaceContainerHigh),
    )
}
